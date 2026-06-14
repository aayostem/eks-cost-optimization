"""
spot_watcher.py
IMDS-based Spot termination watcher.
Polls EC2 metadata every 5 seconds for a termination notice.
When detected: triggers checkpoint save, then graceful exit.

Run as a sidecar thread alongside your training loop.
"""

import logging
import threading
import time
import urllib.request
from typing import Callable, Optional

logger = logging.getLogger(__name__)

IMDS_TOKEN_URL = "http://169.254.169.254/latest/api/token"
IMDS_TERMINATION_URL = "http://169.254.169.254/latest/meta-data/spot/termination-time"
POLL_INTERVAL_SECONDS = 5


class SpotTerminationWatcher:
    """
    Polls IMDS for Spot interruption warnings.

    AWS publishes the termination time approximately 2 minutes before
    the instance is reclaimed. This watcher detects that signal and
    calls your registered callback with the termination timestamp.
    """

    def __init__(self, on_termination: Callable[[str], None]):
        """
        Args:
            on_termination: Callback invoked with the termination timestamp
                           (ISO 8601 UTC string) when interruption is detected.
        """
        self.on_termination = on_termination
        self._stop_event = threading.Event()
        self._thread = threading.Thread(
            target=self._watch_loop,
            daemon=True,
            name="spot-termination-watcher",
        )

    def start(self) -> None:
        self._thread.start()
        logger.info("Spot termination watcher started — polling every 5s")

    def stop(self) -> None:
        self._stop_event.set()

    def _get_imds_token(self) -> Optional[str]:
        """IMDSv2 requires a session token."""
        try:
            req = urllib.request.Request(
                IMDS_TOKEN_URL,
                method="PUT",
                headers={"X-aws-ec2-metadata-token-ttl-seconds": "21600"},
            )
            return urllib.request.urlopen(req, timeout=1).read().decode()
        except Exception:
            return None

    def _check_termination(self, token: str) -> Optional[str]:
        """Returns termination timestamp if interruption is imminent, else None."""
        try:
            req = urllib.request.Request(
                IMDS_TERMINATION_URL,
                headers={"X-aws-ec2-metadata-token": token},
            )
            response = urllib.request.urlopen(req, timeout=1)
            if response.status == 200:
                return response.read().decode()
            return None
        except urllib.error.HTTPError as e:
            if e.code == 404:
                # Normal — no termination scheduled
                return None
            raise
        except Exception:
            return None

    def _watch_loop(self) -> None:
        token = self._get_imds_token()
        if not token:
            logger.warning(
                "Could not get IMDSv2 token — "
                "spot termination watcher disabled (likely not on EC2)"
            )
            return

        while not self._stop_event.is_set():
            termination_time = self._check_termination(token)

            if termination_time:
                logger.warning(
                    "SPOT INTERRUPTION DETECTED",
                    extra={"termination_time": termination_time},
                )
                try:
                    self.on_termination(termination_time)
                except Exception as e:
                    logger.error(f"Termination callback failed: {e}")
                break

            self._stop_event.wait(POLL_INTERVAL_SECONDS)


# Usage in training script:
def make_termination_handler(checkpoint_mgr):
    def handler(termination_time: str):
        logger.warning(f"Termination at {termination_time} — saving checkpoint")
        checkpoint_mgr.interrupted = True
        checkpoint_mgr.save(is_final=True)
        # Give Karpenter's SIGTERM a few seconds to arrive
        time.sleep(5)
        import sys

        sys.exit(0)

    return handler
