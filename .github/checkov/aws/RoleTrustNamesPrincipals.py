from __future__ import annotations

import re
from typing import Any

from checkov.common.models.enums import CheckCategories, CheckResult
from checkov.common.util.type_forcers import extract_policy_dict
from checkov.terraform.checks.data.base_check import BaseDataCheck
from checkov.terraform.checks.resource.base_resource_check import BaseResourceCheck

# A bare account ID or any "...:root" ARN, including ones whose account is still a variable.
ACCOUNT_ROOT = re.compile(r"^\d{12}$|:root$")

# A function call checkov left unresolved, such as `tolist(...)` or `trimsuffix(...)/*`, passes unjudged
# like an interpolation (names_no_one).
EXPRESSION = re.compile(r"^[A-Za-z_][\w:]*\(")

# checkov renders a variable, local or module output it can't resolve as bare text: `var.names`, `role/var.name`.
REFERENCE = re.compile(r"(?:^|[/:])(?:var|local|module)\.[A-Za-z_]")


def as_list(value: Any) -> list[Any]:
    return value if isinstance(value, list) else [value]


def flatten(value: Any) -> list[Any]:
    return [item for v in as_list(value) for item in (flatten(v) if isinstance(v, list) else [v])]


def arn_parts(value: str) -> list[str]:
    """Colon-separated parts; a `${}` interpolation stays whole, colons and all."""
    parts, depth, start = [], 0, 0
    for i, ch in enumerate(value):
        if value.startswith("${", i):
            depth += 1
        elif ch == "}" and depth:
            depth -= 1
        elif ch == ":" and not depth:
            parts.append(value[start:i])
            start = i + 1
    return parts + [value[start:]]


def glob_matches(pattern: str, cells: list[str | None]) -> bool:
    """IAM's `*` and `?` against cells, where None is any digit: greedy, back to the last `*` on a miss."""
    p = c = 0
    star = mark = -1
    while c < len(cells):
        if p < len(pattern) and pattern[p] == "*":
            star, mark, p = p, c, p + 1
        elif p < len(pattern) and (pattern[p] in ("?", cells[c]) or cells[c] is None and pattern[p] in "0123456789"):
            p, c = p + 1, c + 1
        elif star >= 0:
            mark += 1
            p, c = star + 1, mark
        else:
            return False
    return all(ch == "*" for ch in pattern[p:])


def matches_made_up_principal(value: str, parts: list[str], is_arn: bool, resource: str) -> bool:
    """Matches a role or user named `+`: a full ARN by its resource, as wildcards before it only widen it;
    anything else as a whole ARN in some account, a variable matching anything."""
    kinds = ("role", "user")
    if is_arn and len(parts) > 5:
        pattern, templates = resource, [[*f"{kind}/+"] for kind in kinds]
    else:
        partition = parts[1] if is_arn and len(parts) > 1 and not re.search(r"[*?$]", parts[1]) else "aws"
        pattern = re.sub(r"\$\{[^}]*\}", "*", value)
        templates = [[*f"arn:{partition}:iam::", *[None] * 12, *f":{kind}/+"] for kind in kinds]
    return any(glob_matches(pattern, cells) for cells in templates)


def arn_resource(value: str) -> tuple[list[str], bool, str]:
    """Parts, whether it's an ARN, and the resource: everything after the fifth colon, as a role path may hold colons."""
    parts = arn_parts(value)
    is_arn = parts[0] == "arn"
    return parts, is_arn, ":".join(parts[5:]) if is_arn and len(parts) > 5 else parts[-1]


def is_unresolved(value: str) -> bool:
    """A function call checkov left unresolved, or an interpolation or reference in the resource."""
    _, is_arn, resource = arn_resource(value)
    return (not is_arn and bool(EXPRESSION.search(value))) or "${" in resource or bool(REFERENCE.search(resource))


def names_no_one(value: str) -> bool:
    """Matches every role or user: it matches a made-up one, or has no letter or digit after the type."""
    parts, is_arn, resource = arn_resource(value)
    if is_unresolved(value):
        return False
    if matches_made_up_principal(value, parts, is_arn, resource):
        return True
    segments = resource.split("/")
    if len(segments) == 1:  # `*`, `*-*`, or the start of a type then wildcards, such as `role*`
        literal = re.sub(r"[*?]", "", resource)
        typed = re.fullmatch(r"([A-Za-z]*)[*?]+", resource)
        return literal != resource and (
            not re.search(r"[A-Za-z0-9]", literal)
            or bool(typed) and ("role".startswith(typed[1].lower()) or "user".startswith(typed[1].lower()))
        )
    return not any(re.search(r"[A-Za-z0-9]", segment) for segment in segments[1:])


# An operator checkov resolved; an unresolved one reaches the check as its expression, e.g. `var.op`.
OPERATOR = re.compile(r"^[A-Za-z:]+$")

# A literal condition key, `<namespace>:<name>`; checkov leaves one it can't resolve with expression syntax
# (`${var.key}`, `lower(...)`, `var.flag ? "a" : "b"`) or a bare var., local. or module. reference.
KEY = re.compile(r"^[^\s:${}()\[\]?\"']+:[^${}()\[\]?\"']+$")


def is_key(key: Any) -> bool:
    return bool(KEY.match(str(key))) and not REFERENCE.search(str(key))


# Where an expression starts in a key: an interpolation, a bare reference, a call (`provider::ns::f(` too),
# or other expression syntax.
EXPRESSION_START = re.compile(
    r"\$\{|(?:^|(?<=[/:]))(?:var|local|module)\.|[A-Za-z_][\w.]*(?:::[A-Za-z_][\w.]*)*\(|[${}()\[\]?\"']"
)

# An interpolation or object, a call (`provider::ns::f(` too), bare parentheses or an index holding no other;
# each matches anything, so fixed text between them stays.
INNER_SPAN = re.compile(r"\$?\{[^{}]*\}|(?:[A-Za-z_][\w.]*(?:::[A-Za-z_][\w.]*)*)?\([^()]*\)|\[[^\[\]]*\]")


def may_name_principals(key: Any) -> bool:
    """A key checkov left unresolved that could still be aws:PrincipalArn, its expressions matching anything (a key
    with neither a colon nor `${` is one): `${var.ns}:PrincipalArn` could, `aws:PrincipalTag/${lower(var.k)}` can't."""
    k = str(key)
    if is_key(k):
        return False
    if ":" not in k and "${" not in k:
        return True
    pattern = re.sub(r"(?:^|(?<=[/:]))(?:var|local|module)\.[A-Za-z_][\w.-]*", "*", k)
    while (spans := INNER_SPAN.sub("*", pattern)) != pattern:
        pattern = spans
    ends = [m.end() for m in re.finditer(r"[${}()\[\]?\"']", pattern)]
    if ends:  # other syntax (a conditional) matches anything from its first start to its last character
        head, tail = pattern[: EXPRESSION_START.search(pattern).start()], pattern[ends[-1] :]
        pattern = ("" if re.search(r"\s", head) else head) + "*" + ("" if re.search(r"\s", tail) else tail)
    return glob_matches(pattern.lower(), list("aws:principalarn"))


def matches(operator: Any) -> bool:
    """An Equals or Like operator; a Not or Null operator names no principal."""
    op = str(operator).lower()
    return "not" not in op and ("equals" in op or "like" in op)


def could_name(operator: Any) -> bool:
    """An Equals or Like operator, or one checkov left unresolved."""
    return not OPERATOR.match(str(operator)) or matches(operator)


def names_principals(operator: Any, values: Any) -> bool | None:
    """Whether a matching operator's values all name principals, None if checkov left any unresolved.
    Values are OR'ed, so one role/* or user/* admits every role or user in the account."""
    flat = flatten(values)
    # checkov resolves a variable it has no value for to [], so an empty list is unresolved too.
    if not flat or not OPERATOR.match(str(operator)):
        return None
    if not matches(operator) or any(isinstance(v, str) and names_no_one(v) for v in flat):
        return False
    return None if any(isinstance(v, str) and is_unresolved(v) for v in flat) else True


def test_and_key(condition: dict[str, Any]) -> tuple[str, str]:
    return str(as_list(condition.get("test") or [""])[0]), str(as_list(condition.get("variable") or [""])[0])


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
            blocks = list(condition.items()) if isinstance(condition, dict) else []
            results = [
                names_principals(operator, v)
                for operator, block in blocks
                if isinstance(block, dict) and could_name(operator)
                for k, v in block.items()
                if k.lower() == "aws:principalarn"
            ]
            judged = [r for r in results if r is not None]
            # An unresolved Condition, value, or block or key whose operator could name principals, passes
            # unjudged, unless a resolved Equals or Like aws:PrincipalArn block judges the statement.
            unresolved = None in results or not isinstance(condition, dict) or any(
                could_name(op) and (not isinstance(b, dict) or any(may_name_principals(k) for k in b))
                for op, b in blocks
            )
            named = any(judged) or (not judged and unresolved)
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
            unresolved = False
            for c in as_list(statement.get("condition", [])):
                if not isinstance(c, dict):
                    continue
                test, key = test_and_key(c)
                if key.lower() == "aws:principalarn" and could_name(test):
                    # A block checkov resolved to [] keeps the merged values unresolved.
                    merged.setdefault(test, []).extend(flatten(c.get("values", [])) or ["${}"])
                elif may_name_principals(key):
                    unresolved = unresolved or could_name(test)
            # A dynamic condition's values are unresolved, whatever they hold.
            dynamic = [
                c
                for d in as_list(statement.get("dynamic", [])) if isinstance(d, dict)
                for block in as_list(d.get("condition") or []) if isinstance(block, dict)
                for c in as_list(block.get("content", [])) if isinstance(c, dict)
            ]
            for c in dynamic:
                test, key = test_and_key(c)
                if key.lower() == "aws:principalarn" or may_name_principals(key):
                    unresolved = unresolved or could_name(test)
            results = [names_principals(test, values) for test, values in merged.items()]
            judged = [r for r in results if r is not None]
            unresolved = unresolved or None in results
            named = any(judged) or (not judged and unresolved)
            if roots and not named:
                return CheckResult.FAILED
        return CheckResult.PASSED


check = RoleTrustNamesPrincipals()
data_check = PolicyDocumentTrustNamesPrincipals()
