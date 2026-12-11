"""Analyse again the attachments whose last malware scan gave no verdict."""

import logging

from django.core.files.storage import default_storage
from django.core.management.base import BaseCommand

from botocore.exceptions import ClientError
from lasuite.malware_detection import malware_detection
from lasuite.malware_detection.models import MalwareDetection, MalwareDetectionStatus

from core import enums
from core.utils.dicts import lowercase_keys

logger = logging.getLogger(__name__)

# The scanner refused the file because it is too large: analysing it again cannot succeed.
TOO_LARGE_ERROR_CODE = 413


class Command(BaseCommand):
    """
    Submit again to the malware scanner the attachments left unavailable because
    the scanner gave no verdict (unreachable once its retries ran out, worker
    failure, file too large).

    Such an attachment is kept in its document with its status "processing", and the
    failed analysis stays recorded. A file reported as infected or partially
    scanned is deleted from the storage, so a failed analysis whose file still exists
    and is not ready is one that gave no verdict. Each one is submitted again and
    its old record is removed; a "safe" verdict then makes the attachment available.
    A file the scanner found too large is not submitted again, it could never succeed:
    it is listed and stays unavailable, to be removed by hand or analysed once the
    scanner limit is raised.
    """

    help = (
        "Analyse again the attachments whose last malware scan gave no verdict "
        "(failed analysis, file still stored and not ready)."
    )

    def add_arguments(self, parser):
        parser.add_argument(
            "--dry-run",
            action="store_true",
            help="List the attachments that would be analysed again, and submit nothing.",
        )

    def handle(self, *args, **options):
        """Submit again every failed analysis whose file is still waiting for a verdict."""
        dry_run = options["dry_run"]
        s3_client = default_storage.connection.meta.client
        bucket_name = default_storage.bucket_name

        submitted = skipped = too_large = 0
        records = MalwareDetection.objects.filter(
            status=MalwareDetectionStatus.FAILED
        ).order_by("created_at")
        for record in records:
            path = record.path
            try:
                head_resp = s3_client.head_object(Bucket=bucket_name, Key=path)
            except ClientError:
                # The file is gone (deleted as infected, or with its document)
                skipped += 1
                continue

            metadata = lowercase_keys(head_resp.get("Metadata", {}))
            if (
                metadata.get("status", enums.DocumentAttachmentStatus.READY)
                == enums.DocumentAttachmentStatus.READY
            ):
                skipped += 1
                continue

            document_id = (record.parameters or {}).get("document_id")
            if record.error_code == TOO_LARGE_ERROR_CODE:
                too_large += 1
                self.stdout.write(
                    f"Too large to scan: {path} (document {document_id}) is kept "
                    "unavailable; remove it by hand or raise the scanner limit."
                )
                continue

            self.stdout.write(
                f"{'Would analyse' if dry_run else 'Analysing'} again {path} "
                f"(document {document_id}, error code {record.error_code})"
            )
            if dry_run:
                submitted += 1
                continue

            malware_detection.analyse_file(path, document_id=document_id)
            record.delete()
            submitted += 1

        logger.info(
            "Attachments analysed again: %d, too large: %d, skipped: %d (dry run: %s)",
            submitted,
            too_large,
            skipped,
            dry_run,
        )
        self.stdout.write(
            f"{submitted} attachment(s) {'to analyse again' if dry_run else 'submitted again'}, "
            f"{too_large} too large to scan, {skipped} skipped."
        )
