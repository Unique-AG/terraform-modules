from __future__ import annotations

import re
from typing import Any

from checkov.common.models.enums import CheckCategories, CheckResult
from checkov.common.util.type_forcers import extract_policy_dict
from checkov.terraform.checks.data.base_check import BaseDataCheck
from checkov.terraform.checks.resource.base_resource_check import BaseResourceCheck

# A bare account ID or any "...:root" ARN, including ones whose account is still a variable.
ACCOUNT_ROOT = re.compile(r"^\d{12}$|:root$")

# A value that names no principal: anything, or any role or user, in an account (`*`, `role/*`,
# `role/**`, `user/*`, `*/*`). The account part is an ID or an interpolation, which may hold a
# colon; it stops at the first colon outside `${}`, as a role path may hold colons too.
WILDCARD_ONLY = re.compile(r"^[*?]+$|^arn:[^:]*:iam::(?:\$\{[^}]*\}|[^:$])*:(?:(?:role|user)/?)?[*?/]*$")


def as_list(value: Any) -> list[Any]:
    return value if isinstance(value, list) else [value]


def flatten(value: Any) -> list[Any]:
    return [item for v in as_list(value) for item in (flatten(v) if isinstance(v, list) else [v])]


# An operator checkov resolved; an unresolved one reaches the check as its expression, e.g. `var.op`.
OPERATOR = re.compile(r"^[A-Za-z:]+$")


def names_principals(operator: Any, values: Any) -> bool:
    """A matching operator whose values are all named. Values are OR'ed, so one role/* or user/*
    admits every role or user in the account; a Not or Null operator names none either."""
    flat = flatten(values)
    # checkov resolves a variable it has no value for to [], and an empty list admits no one.
    if not flat or not OPERATOR.match(str(operator)):
        return True
    op = str(operator).lower()
    if "not" in op or not ("equals" in op or "like" in op):
        return False
    return not any(isinstance(v, str) and WILDCARD_ONLY.search(v) for v in flat)


def is_assume(actions: Any) -> bool:
    return any(isinstance(a, str) and a.lower().startswith(("sts:assumerole", "sts:*")) for a in as_list(actions))


NAME = "Ensure a role trusting an account root names its principals with aws:PrincipalArn"
ID = "CKV_UQ_AWS_1"


class RoleTrustNamesPrincipals(BaseResourceCheck):
    def __init__(self) -> None:
        super().__init__(name=NAME, id=ID, categories=(CheckCategories.IAM,), supported_resources=("aws_iam_role",))

    def scan_resource_conf(self, conf: dict[str, list[Any]]) -> CheckResult:
        policy = extract_policy_dict(conf.get("assume_role_policy", [None])[0])
        if not policy:
            return CheckResult.UNKNOWN
        for statement in as_list(policy.get("Statement", [])):
            if not isinstance(statement, dict) or statement.get("Effect") == "Deny":
                continue
            principal = statement.get("Principal")
            roots = [p for p in as_list(principal.get("AWS", [])) if isinstance(p, str) and ACCOUNT_ROOT.search(p)] \
                if isinstance(principal, dict) else []
            condition = statement.get("Condition") or {}
            named = any(
                isinstance(block, dict)
                and any(k.lower() == "aws:principalarn" and names_principals(operator, v) for k, v in block.items())
                for operator, block in condition.items()
            )
            if roots and not named:
                return CheckResult.FAILED
        return CheckResult.PASSED


class PolicyDocumentTrustNamesPrincipals(BaseDataCheck):
    def __init__(self) -> None:
        super().__init__(name=NAME, id=ID, categories=(CheckCategories.IAM,), supported_data=("aws_iam_policy_document",))

    def scan_data_conf(self, conf: dict[str, list[Any]]) -> CheckResult:
        for statement in as_list(conf.get("statement", [])):
            if not isinstance(statement, dict) or as_list(statement.get("effect", ["Allow"]))[0] == "Deny":
                continue
            if not is_assume(sum((as_list(a) for a in statement.get("actions", [])), [])):
                continue
            roots = [
                identifier
                for block in as_list(statement.get("principals", []))
                if isinstance(block, dict) and as_list(block.get("type", [""]))[0] == "AWS"
                for identifier in sum((as_list(i) for i in block.get("identifiers", [])), [])
                if isinstance(identifier, str) and ACCOUNT_ROOT.search(identifier)
            ]
            # The provider merges blocks with the same test and variable into one list of OR'ed values.
            merged: dict[str, list[Any]] = {}
            for c in as_list(statement.get("condition", [])):
                if isinstance(c, dict) and str(as_list(c.get("variable", [""]))[0]).lower() == "aws:principalarn":
                    merged.setdefault(str(as_list(c.get("test", [""]))[0]), []).extend(flatten(c.get("values", [])))
            named = any(names_principals(test, values) for test, values in merged.items())
            if roots and not named:
                return CheckResult.FAILED
        return CheckResult.PASSED


check = RoleTrustNamesPrincipals()
data_check = PolicyDocumentTrustNamesPrincipals()
