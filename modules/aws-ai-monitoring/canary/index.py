"""Canary of an AI services account.

Each run calls one application inference profile once with a fixed request, then records
Success (1 or 0) and, on success, Latency in milliseconds, with the dimension Profile. It logs
the outcome, never the request or the answer.
"""

import json
import os
import time

import boto3
from botocore.config import Config
from botocore.exceptions import BotoCoreError, ClientError

# The module writes config.json beside this file; the tests point CANARY_CONFIG elsewhere.
CONFIG_PATH = os.environ.get("CANARY_CONFIG", os.path.join(os.path.dirname(__file__), "config.json"))
with open(CONFIG_PATH, encoding="utf-8") as config_file:
    METRIC_NAMESPACE = json.load(config_file)["metric_namespace"]

PROMPT = "Reply with the single word: ok"

# One attempt per run, so a failure is recorded rather than retried away, and an answer that
# takes longer than the function's timeout is a failure.
bedrock = boto3.client(
    "bedrock-runtime",
    config=Config(retries={"total_max_attempts": 1, "mode": "standard"}, connect_timeout=5, read_timeout=50),
)
cloudwatch = boto3.client("cloudwatch")


def call(profile_arn, request_body):
    """Calls the profile through Converse, or InvokeModel with the given body."""
    if request_body is None:
        bedrock.converse(
            modelId=profile_arn,
            messages=[{"role": "user", "content": [{"text": PROMPT}]}],
            inferenceConfig={"maxTokens": 10, "temperature": 0},
        )
    else:
        response = bedrock.invoke_model(
            modelId=profile_arn,
            body=request_body,
            contentType="application/json",
            accept="application/json",
        )
        response["body"].read()


def handler(event, _context):
    profile = event["profile"]
    error = None
    started = time.monotonic()
    try:
        call(event["profile_arn"], event.get("request_body"))
    except ClientError as exc:
        error = exc.response.get("Error", {}).get("Code", "ClientError")
    except BotoCoreError as exc:
        error = type(exc).__name__
    latency_ms = (time.monotonic() - started) * 1000

    dimensions = [{"Name": "Profile", "Value": profile}]
    metrics = [{"MetricName": "Success", "Dimensions": dimensions, "Value": 0 if error else 1, "Unit": "Count"}]
    if error is None:
        metrics.append({"MetricName": "Latency", "Dimensions": dimensions, "Value": latency_ms, "Unit": "Milliseconds"})
    cloudwatch.put_metric_data(Namespace=METRIC_NAMESPACE, MetricData=metrics)

    outcome = {"profile": profile, "success": error is None, "latency_ms": round(latency_ms), "error": error}
    print(json.dumps(outcome))
    return outcome
