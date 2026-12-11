"""Unit tests for index.py: python3 -m unittest discover -s <this directory>.
The AWS SDK is replaced by stubs, so the tests run without it."""

import contextlib
import io
import json
import os
import sys
import tempfile
import types
import unittest

with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as f:
    json.dump({"metric_namespace": "AIServices/Canary"}, f)
os.environ["CANARY_CONFIG"] = f.name


class ClientError(Exception):
    def __init__(self, code):
        super().__init__(code)
        self.response = {"Error": {"Code": code}}


class BotoCoreError(Exception):
    pass


class ReadTimeoutError(BotoCoreError):
    pass


boto3 = types.ModuleType("boto3")
boto3.client = lambda *args, **kwargs: None
botocore = types.ModuleType("botocore")
botocore_config = types.ModuleType("botocore.config")
botocore_config.Config = lambda **kwargs: kwargs
botocore_exceptions = types.ModuleType("botocore.exceptions")
botocore_exceptions.ClientError = ClientError
botocore_exceptions.BotoCoreError = BotoCoreError
sys.modules.update({"boto3": boto3, "botocore": botocore, "botocore.config": botocore_config, "botocore.exceptions": botocore_exceptions})
sys.path.insert(0, os.path.dirname(__file__))

import index  # noqa: E402

PROFILE_ARN = "arn:aws:bedrock:us-east-1:123456789012:application-inference-profile/abc123"


class Body:
    def read(self):
        return b"{}"


class Bedrock:
    def __init__(self, error=None):
        self.error = error
        self.calls = []

    def converse(self, **kwargs):
        self.calls.append(("converse", kwargs))
        if self.error:
            raise self.error

    def invoke_model(self, **kwargs):
        self.calls.append(("invoke_model", kwargs))
        if self.error:
            raise self.error
        return {"body": Body()}


class CloudWatch:
    def __init__(self, error=None):
        self.calls = []
        self.error = error

    def put_metric_data(self, **kwargs):
        self.calls.append(kwargs)
        if self.error:
            raise self.error


class Canary(unittest.TestCase):
    def run_canary(self, bedrock, request_body=None):
        index.bedrock = bedrock
        index.cloudwatch = CloudWatch()
        event = {"profile": "nova-pro", "profile_arn": PROFILE_ARN, "request_body": request_body}
        return index.handler(event, None), index.cloudwatch.calls

    def test_an_answer_records_success_and_latency(self):
        bedrock = Bedrock()
        outcome, metrics = self.run_canary(bedrock)
        self.assertTrue(outcome["success"])
        self.assertEqual(bedrock.calls[0][0], "converse")
        self.assertEqual(bedrock.calls[0][1]["modelId"], PROFILE_ARN)
        # Some models refuse sampling parameters, so the request sets only the token cap.
        self.assertEqual(bedrock.calls[0][1]["inferenceConfig"], {"maxTokens": 10})
        self.assertEqual(metrics[0]["Namespace"], "AIServices/Canary")
        data = {m["MetricName"]: m for m in metrics[0]["MetricData"]}
        self.assertEqual(data["Success"]["Value"], 1)
        self.assertEqual(data["Latency"]["Unit"], "Milliseconds")
        self.assertEqual(data["Success"]["Dimensions"], [{"Name": "Profile", "Value": "nova-pro"}])

    def test_a_request_body_goes_through_invoke_model(self):
        bedrock = Bedrock()
        outcome, _ = self.run_canary(bedrock, request_body='{"inputText": "ok"}')
        self.assertTrue(outcome["success"])
        self.assertEqual(bedrock.calls[0][0], "invoke_model")
        self.assertEqual(bedrock.calls[0][1]["body"], '{"inputText": "ok"}')

    def test_a_refusal_records_failure_without_latency(self):
        outcome, metrics = self.run_canary(Bedrock(error=ClientError("ThrottlingException")))
        self.assertEqual(outcome["error"], "ThrottlingException")
        self.assertEqual([(m["MetricName"], m["Value"]) for m in metrics[0]["MetricData"]], [("Success", 0)])

    def test_a_timeout_records_failure(self):
        outcome, metrics = self.run_canary(Bedrock(error=ReadTimeoutError()))
        self.assertEqual(outcome["error"], "ReadTimeoutError")
        self.assertEqual(metrics[0]["MetricData"][0]["Value"], 0)

    def test_the_log_line_holds_no_content(self):
        outcome, _ = self.run_canary(Bedrock())
        self.assertEqual(set(outcome), {"profile", "success", "latency_ms", "error"})

    def test_the_outcome_is_logged_when_the_metrics_fail(self):
        index.bedrock = Bedrock()
        index.cloudwatch = CloudWatch(error=ClientError("AccessDeniedException"))
        log = io.StringIO()
        with contextlib.redirect_stdout(log), self.assertRaises(ClientError):
            index.handler({"profile": "nova-pro", "profile_arn": PROFILE_ARN}, None)
        logged = json.loads(log.getvalue())
        self.assertEqual((logged["profile"], logged["success"], logged["error"]), ("nova-pro", True, None))


if __name__ == "__main__":
    unittest.main()
