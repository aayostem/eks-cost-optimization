"""
rds-scheduler.py
RDS start/stop scheduler triggered by EventBridge.
Tags resources with Schedule=dev-hours to opt in.
Logs all state changes to CloudWatch for audit trail.
"""

import json
import logging
import os
from datetime import datetime, timezone

import boto3

logger = logging.getLogger()
logger.setLevel(logging.INFO)

rds = boto3.client("rds")


def lambda_handler(event: dict, context) -> dict:
    action = event.get("action")  # "start" or "stop"
    now = datetime.now(timezone.utc)

    if action not in ("start", "stop"):
        raise ValueError(f"Invalid action: {action}. Must be 'start' or 'stop'.")

    logger.info(
        json.dumps(
            {
                "action": action,
                "timestamp": now.isoformat(),
                "day_of_week": now.strftime("%A"),
            }
        )
    )

    # Find all instances tagged with Schedule=dev-hours
    instances = _get_scheduled_instances()
    results = []

    for instance in instances:
        identifier = instance["DBInstanceIdentifier"]
        current_status = instance["DBInstanceStatus"]
        arn = instance["DBInstanceArn"]

        try:
            if action == "stop" and current_status == "available":
                rds.stop_db_instance(DBInstanceIdentifier=identifier)
                logger.info(
                    json.dumps(
                        {
                            "action": "stopped",
                            "instance": identifier,
                            "previous_status": current_status,
                        }
                    )
                )
                results.append({"instance": identifier, "action": "stopped"})

            elif action == "start" and current_status == "stopped":
                rds.start_db_instance(DBInstanceIdentifier=identifier)
                logger.info(
                    json.dumps(
                        {
                            "action": "started",
                            "instance": identifier,
                            "previous_status": current_status,
                        }
                    )
                )
                results.append({"instance": identifier, "action": "started"})

            else:
                logger.info(
                    json.dumps(
                        {
                            "action": "skipped",
                            "instance": identifier,
                            "reason": f"status={current_status} does not match action={action}",
                        }
                    )
                )
                results.append(
                    {
                        "instance": identifier,
                        "action": "skipped",
                        "status": current_status,
                    }
                )

        except rds.exceptions.InvalidDBInstanceStateFault as e:
            logger.warning(
                json.dumps(
                    {
                        "action": "error",
                        "instance": identifier,
                        "error": str(e),
                    }
                )
            )
            results.append({"instance": identifier, "action": "error", "error": str(e)})

    return {
        "statusCode": 200,
        "action": action,
        "timestamp": now.isoformat(),
        "results": results,
        "total_affected": len([r for r in results if r["action"] != "skipped"]),
    }


def _get_scheduled_instances() -> list:
    """Return all RDS instances tagged with Schedule=dev-hours."""
    paginator = rds.get_paginator("describe_db_instances")
    all_instances = []

    for page in paginator.paginate():
        for instance in page["DBInstances"]:
            tags_response = rds.list_tags_for_resource(
                ResourceName=instance["DBInstanceArn"]
            )
            tags = {tag["Key"]: tag["Value"] for tag in tags_response["TagList"]}

            if tags.get("Schedule") == "dev-hours":
                all_instances.append(instance)

    return all_instances
