"""
checkpoint_manager.py
Production checkpoint manager for Spot-interrupted ML training.

Design decisions:
- S3 as checkpoint store (survives instance termination)
- Atomic writes via multipart upload (no partial checkpoints)
- SHA-256 verification (detect corruption before loading)
- Keep last 3 checkpoints (rolling window, S3 cost controlled)
- SIGTERM + SIGINT handlers (Karpenter sends SIGTERM on drain)
- Separate metadata from weights (fast status checks)
"""

import hashlib
import json
import logging
import os
import signal
import sys
import tempfile
import threading
import time
from dataclasses import dataclass, asdict
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, Optional

import boto3
from botocore.exceptions import ClientError

logger = logging.getLogger(__name__)


@dataclass
class CheckpointMetadata:
    job_id: str
    epoch: int
    step: int
    loss: float
    metric: float
    timestamp: str
    instance_id: str
    capacity_type: str  # "spot" or "on-demand"
    sha256: str  # checksum of the weights file
    training_seconds: float  # total seconds of actual training
    interruption_count: int  # how many times this job was interrupted


class CheckpointManager:
    """
    Thread-safe checkpoint manager with Spot interruption handling.

    Usage:
        mgr = CheckpointManager(
            job_id="risk-model-v3-run-001",
            bucket="checkpoints-123456789012",
            model=model,
            optimizer=optimizer,
        )
        start_epoch, _ = mgr.load_latest()

        for epoch in range(start_epoch, MAX_EPOCHS):
            loss = train_one_epoch(model, optimizer, dataloader)
            mgr.update(epoch=epoch, loss=loss, metric=accuracy)

            if epoch % CHECKPOINT_INTERVAL == 0:
                mgr.save()

            if mgr.interrupted:
                break
    """

    CHECKPOINT_INTERVAL_SECONDS = 600  # save every 10 min regardless of epoch
    MAX_CHECKPOINTS_TO_KEEP = 3

    def __init__(
        self,
        job_id: str,
        bucket: str,
        model: Any,
        optimizer: Any,
        region: str = "us-east-1",
    ):
        self.job_id = job_id
        self.bucket = bucket
        self.model = model
        self.optimizer = optimizer
        self.s3 = boto3.client("s3", region_name=region)

        self.current_epoch = 0
        self.current_step = 0
        self.current_loss = float("inf")
        self.current_metric = 0.0
        self.training_start = time.monotonic()
        self.interruption_count = 0
        self.interrupted = False

        self._last_checkpoint_time = time.monotonic()
        self._save_lock = threading.Lock()
        self._instance_id = self._get_instance_id()
        self._capacity_type = self._get_capacity_type()

        # Register signal handlers for graceful shutdown
        signal.signal(signal.SIGTERM, self._handle_signal)
        signal.signal(signal.SIGINT, self._handle_signal)

        # Background thread for time-based checkpointing
        self._checkpoint_thread = threading.Thread(
            target=self._periodic_checkpoint_loop,
            daemon=True,
        )
        self._checkpoint_thread.start()

        logger.info(
            "CheckpointManager initialised",
            extra={
                "job_id": job_id,
                "instance_id": self._instance_id,
                "capacity_type": self._capacity_type,
                "bucket": bucket,
            },
        )

    def _handle_signal(self, signum: int, frame: Any) -> None:
        """Handle SIGTERM (Karpenter drain) and SIGINT (Ctrl+C)."""
        signal_name = "SIGTERM" if signum == 15 else "SIGINT"
        logger.warning(
            f"Received {signal_name} — saving final checkpoint before exit",
            extra={"job_id": self.job_id, "epoch": self.current_epoch},
        )
        self.interrupted = True
        self.interruption_count += 1

        try:
            self.save(is_final=True)
            logger.info(
                "Final checkpoint saved successfully — safe to terminate",
                extra={"job_id": self.job_id},
            )
        except Exception as e:
            logger.error(f"Failed to save final checkpoint: {e}")
        finally:
            # Allow Karpenter's 2-minute window — exit cleanly
            sys.exit(0)

    def _periodic_checkpoint_loop(self) -> None:
        """Background thread: save checkpoint every CHECKPOINT_INTERVAL_SECONDS."""
        while not self.interrupted:
            time.sleep(30)  # check every 30 seconds
            elapsed = time.monotonic() - self._last_checkpoint_time
            if elapsed >= self.CHECKPOINT_INTERVAL_SECONDS:
                try:
                    self.save()
                except Exception as e:
                    logger.error(f"Periodic checkpoint failed: {e}")

    def update(
        self,
        epoch: int,
        step: int = 0,
        loss: float = float("inf"),
        metric: float = 0.0,
    ) -> None:
        """Update current training state (call after each epoch/step)."""
        self.current_epoch = epoch
        self.current_step = step
        self.current_loss = loss
        self.current_metric = metric

    def save(self, is_final: bool = False) -> str:
        """
        Save checkpoint to S3 atomically.
        Returns the S3 key of the saved checkpoint.
        """
        with self._save_lock:
            checkpoint_key = (
                f"checkpoints/{self.job_id}/"
                f"epoch-{self.current_epoch:05d}-step-{self.current_step:08d}.pt"
            )

            with tempfile.NamedTemporaryFile(suffix=".pt", delete=False) as tmp:
                tmp_path = tmp.name

            try:
                import torch

                # Save model and optimizer state
                torch.save(
                    {
                        "epoch": self.current_epoch,
                        "step": self.current_step,
                        "model_state_dict": self.model.state_dict(),
                        "optimizer_state_dict": self.optimizer.state_dict(),
                        "loss": self.current_loss,
                        "metric": self.current_metric,
                        "interruption_count": self.interruption_count,
                        "training_seconds": time.monotonic() - self.training_start,
                    },
                    tmp_path,
                )

                # Compute SHA-256 for integrity verification
                sha256 = self._sha256_file(tmp_path)

                # Upload to S3
                self.s3.upload_file(
                    tmp_path,
                    self.bucket,
                    checkpoint_key,
                    ExtraArgs={
                        "ServerSideEncryption": "aws:kms",
                        "Metadata": {
                            "job-id": self.job_id,
                            "epoch": str(self.current_epoch),
                            "sha256": sha256,
                        },
                    },
                )

                # Save metadata separately (fast to read — no weights download needed)
                metadata = CheckpointMetadata(
                    job_id=self.job_id,
                    epoch=self.current_epoch,
                    step=self.current_step,
                    loss=self.current_loss,
                    metric=self.current_metric,
                    timestamp=datetime.now(timezone.utc).isoformat(),
                    instance_id=self._instance_id,
                    capacity_type=self._capacity_type,
                    sha256=sha256,
                    training_seconds=time.monotonic() - self.training_start,
                    interruption_count=self.interruption_count,
                )

                self.s3.put_object(
                    Bucket=self.bucket,
                    Key=f"checkpoints/{self.job_id}/latest-metadata.json",
                    Body=json.dumps(asdict(metadata), indent=2),
                    ServerSideEncryption="aws:kms",
                )

                self._last_checkpoint_time = time.monotonic()

                logger.info(
                    "Checkpoint saved",
                    extra={
                        "job_id": self.job_id,
                        "epoch": self.current_epoch,
                        "loss": self.current_loss,
                        "s3_key": checkpoint_key,
                        "is_final": is_final,
                    },
                )

                # Cleanup old checkpoints
                self._cleanup_old_checkpoints()

                return checkpoint_key

            finally:
                Path(tmp_path).unlink(missing_ok=True)

    def load_latest(self) -> tuple[int, Optional[float]]:
        """
        Load the latest checkpoint from S3.
        Returns (start_epoch, last_loss) or (0, None) if no checkpoint exists.
        """
        try:
            # Read metadata first — fast check without downloading weights
            response = self.s3.get_object(
                Bucket=self.bucket,
                Key=f"checkpoints/{self.job_id}/latest-metadata.json",
            )
            metadata = CheckpointMetadata(**json.loads(response["Body"].read()))

            logger.info(
                "Found existing checkpoint",
                extra={
                    "job_id": self.job_id,
                    "epoch": metadata.epoch,
                    "loss": metadata.loss,
                    "interruption_count": metadata.interruption_count,
                    "capacity_type": metadata.capacity_type,
                },
            )

            # Download the weights file
            checkpoint_key = (
                f"checkpoints/{self.job_id}/"
                f"epoch-{metadata.epoch:05d}-step-{metadata.step:08d}.pt"
            )

            with tempfile.NamedTemporaryFile(suffix=".pt", delete=False) as tmp:
                tmp_path = tmp.name

            try:
                self.s3.download_file(self.bucket, checkpoint_key, tmp_path)

                # Verify integrity before loading
                actual_sha256 = self._sha256_file(tmp_path)
                if actual_sha256 != metadata.sha256:
                    raise ValueError(
                        f"Checkpoint integrity check failed: "
                        f"expected {metadata.sha256}, got {actual_sha256}"
                    )

                import torch

                checkpoint = torch.load(tmp_path, map_location="cpu")
                self.model.load_state_dict(checkpoint["model_state_dict"])
                self.optimizer.load_state_dict(checkpoint["optimizer_state_dict"])
                self.interruption_count = checkpoint.get("interruption_count", 0) + 1

                # Resume from the next epoch
                start_epoch = metadata.epoch + 1
                self.current_epoch = start_epoch

                logger.info(
                    "Checkpoint loaded — resuming training",
                    extra={
                        "job_id": self.job_id,
                        "resuming_from_epoch": start_epoch,
                        "previous_loss": metadata.loss,
                        "total_interruptions": self.interruption_count,
                    },
                )

                return start_epoch, metadata.loss

            finally:
                Path(tmp_path).unlink(missing_ok=True)

        except ClientError as e:
            if e.response["Error"]["Code"] == "NoSuchKey":
                logger.info(
                    "No checkpoint found — starting from epoch 0",
                    extra={"job_id": self.job_id},
                )
                return 0, None
            raise

    def _cleanup_old_checkpoints(self) -> None:
        """Keep only the N most recent checkpoints."""
        try:
            response = self.s3.list_objects_v2(
                Bucket=self.bucket,
                Prefix=f"checkpoints/{self.job_id}/epoch-",
            )

            if "Contents" not in response:
                return

            # Sort by last modified, newest first
            objects = sorted(
                response["Contents"],
                key=lambda x: x["LastModified"],
                reverse=True,
            )

            # Delete everything beyond the keep window
            to_delete = objects[self.MAX_CHECKPOINTS_TO_KEEP :]
            if to_delete:
                self.s3.delete_objects(
                    Bucket=self.bucket,
                    Delete={"Objects": [{"Key": obj["Key"]} for obj in to_delete]},
                )
                logger.debug(
                    f"Deleted {len(to_delete)} old checkpoints",
                    extra={"job_id": self.job_id},
                )
        except Exception as e:
            logger.warning(f"Checkpoint cleanup failed (non-fatal): {e}")

    @staticmethod
    def _sha256_file(path: str) -> str:
        h = hashlib.sha256()
        with open(path, "rb") as f:
            for chunk in iter(lambda: f.read(8192), b""):
                h.update(chunk)
        return h.hexdigest()

    @staticmethod
    def _get_instance_id() -> str:
        try:
            import urllib.request

            req = urllib.request.Request(
                "http://169.254.169.254/latest/meta-data/instance-id",
                headers={"X-aws-ec2-metadata-token-ttl-seconds": "21600"},
            )
            return urllib.request.urlopen(req, timeout=1).read().decode()
        except Exception:
            return "local"

    @staticmethod
    def _get_capacity_type() -> str:
        try:
            import urllib.request

            req = urllib.request.Request(
                "http://169.254.169.254/latest/meta-data/instance-life-cycle",
                headers={"X-aws-ec2-metadata-token-ttl-seconds": "21600"},
            )
            return urllib.request.urlopen(req, timeout=1).read().decode()
        except Exception:
            return "unknown"
