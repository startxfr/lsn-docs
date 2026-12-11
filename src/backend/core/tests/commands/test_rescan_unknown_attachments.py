"""Unit tests for the `rescan_unknown_attachments` management command."""

from io import StringIO
from unittest import mock
from uuid import uuid4

from django.core.files.storage import default_storage
from django.core.management import call_command

import pytest
from lasuite.malware_detection.models import MalwareDetection, MalwareDetectionStatus

from core.enums import DocumentAttachmentStatus

pytestmark = pytest.mark.django_db


@pytest.fixture(autouse=True, name="mock_scanner")
def mock_scanner_fixture():
    """Stand in for the malware detection backend, which would queue a real scan."""
    with mock.patch(
        "core.management.commands.rescan_unknown_attachments.malware_detection"
    ) as scanner:
        yield scanner


def put_attachment(key, status):
    """Store a file the way the attachment upload does, with its status metadata."""
    default_storage.connection.meta.client.put_object(
        Bucket=default_storage.bucket_name,
        Key=key,
        Body=b"test",
        Metadata={"status": status.value},
    )


def failed_record(path, error_code=9100, document_id=None, status=None):
    """A failed analysis, as the malware detection backend keeps it."""
    return MalwareDetection.objects.create(
        path=path,
        status=status or MalwareDetectionStatus.FAILED,
        error_code=error_code,
        error_msg="no verdict",
        backend="FileScannerBackend",
        parameters={"document_id": str(document_id or uuid4())},
    )


@pytest.fixture(name="keys")
def keys_fixture():
    """Unique storage keys, deleted at the end of the test."""
    keys = {name: f"rescan/{uuid4()}/{name}.txt" for name in ("pending", "ready")}
    yield keys
    for key in keys.values():
        default_storage.delete(key)


def test_rescan_unknown_attachments_submits_the_waiting_files_again(keys, mock_scanner):
    """
    A failed analysis whose file is still stored and not ready is submitted again
    with its document, and its old record is removed.
    """
    document_id = uuid4()
    put_attachment(keys["pending"], DocumentAttachmentStatus.PROCESSING)
    failed_record(keys["pending"], error_code=9100, document_id=document_id)

    out = StringIO()
    call_command("rescan_unknown_attachments", stdout=out)

    mock_scanner.analyse_file.assert_called_once_with(
        keys["pending"], document_id=str(document_id)
    )
    assert not MalwareDetection.objects.filter(path=keys["pending"]).exists()
    assert (
        "1 attachment(s) submitted again, 0 too large to scan, 0 skipped."
        in out.getvalue()
    )


def test_rescan_unknown_attachments_skips_ready_missing_and_running_analyses(
    keys, mock_scanner
):
    """
    A file that is ready, a file that is gone (deleted as infected) and an analysis
    that is not failed are left alone.
    """
    put_attachment(keys["ready"], DocumentAttachmentStatus.READY)
    failed_record(keys["ready"])
    gone = f"rescan/{uuid4()}/gone.txt"
    failed_record(gone, error_code=4000)
    put_attachment(keys["pending"], DocumentAttachmentStatus.PROCESSING)
    running = failed_record(keys["pending"], status=MalwareDetectionStatus.PROCESSING)

    out = StringIO()
    call_command("rescan_unknown_attachments", stdout=out)

    mock_scanner.analyse_file.assert_not_called()
    assert MalwareDetection.objects.filter(path=keys["ready"]).exists()
    assert MalwareDetection.objects.filter(path=gone).exists()
    running.refresh_from_db()
    assert running.status == MalwareDetectionStatus.PROCESSING
    assert (
        "0 attachment(s) submitted again, 0 too large to scan, 2 skipped."
        in out.getvalue()
    )


def test_rescan_unknown_attachments_dry_run_submits_nothing(keys, mock_scanner):
    """With --dry-run the attachments are listed, nothing is submitted or removed."""
    put_attachment(keys["pending"], DocumentAttachmentStatus.PROCESSING)
    failed_record(keys["pending"], error_code=5000)

    out = StringIO()
    call_command("rescan_unknown_attachments", "--dry-run", stdout=out)

    mock_scanner.analyse_file.assert_not_called()
    assert MalwareDetection.objects.filter(path=keys["pending"]).exists()
    assert f"Would analyse again {keys['pending']}" in out.getvalue()
    assert (
        "1 attachment(s) to analyse again, 0 too large to scan, 0 skipped."
        in out.getvalue()
    )


def test_rescan_unknown_attachments_leaves_a_too_large_file_alone(keys, mock_scanner):
    """
    A file the scanner found too large (413) can never be analysed: it is listed, not
    submitted again, and its record is kept so that it stays visible.
    """
    document_id = uuid4()
    put_attachment(keys["pending"], DocumentAttachmentStatus.PROCESSING)
    failed_record(keys["pending"], error_code=413, document_id=document_id)

    out = StringIO()
    call_command("rescan_unknown_attachments", stdout=out)

    mock_scanner.analyse_file.assert_not_called()
    assert MalwareDetection.objects.filter(path=keys["pending"]).exists()
    assert (
        f"Too large to scan: {keys['pending']} (document {document_id}) is kept "
        "unavailable; remove it by hand or raise the scanner limit."
    ) in out.getvalue()
    assert "0 attachment(s) submitted again, 1 too large to scan, 0 skipped." in (
        out.getvalue()
    )
