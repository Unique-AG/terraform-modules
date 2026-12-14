# AWS infrastructure as code standard

This standard sets the rules for the Terraform code that defines Unique's AWS estate. That code is the AWS modules in this repository and every layer in the landing zone that calls them. A layer here is a Terraform root configuration, not one of DESIGN.md's identity, perimeter and workloads areas. It builds on two guides and adds Unique's own rules:

- [HashiCorp's Terraform style guide](https://developer.hashicorp.com/terraform/language/style) covers layout, naming and formatting.
- [AWS Prescriptive Guidance: best practices for the Terraform AWS provider](https://docs.aws.amazon.com/prescriptive-guidance/latest/terraform-aws-provider-best-practices/introduction.html) covers security, structure and the AWS provider.

Where a rule here differs from a guide, the rule here applies. The [design principles](./DESIGN.md) and the [contribution rules](./CONTRIBUTING.md) apply as well. The standard changes by pull request and is reviewed like the code it governs.

Each rule says how it is checked. The **gate** is the set of required checks a pull request passes before it can merge. **Review** is the approval of a code owner who isn't the author. The gate checks what its tools can check, and review covers the rest.

## Rules

### IAC-01 Style and layout

Format with `terraform fmt` and follow the style guide. Put each module in its own directory, with `main.tf`, `variables.tf`, `outputs.tf` and a README that terraform-docs generates, and the `terraform` block in a file of its own. Use snake_case names that don't repeat the resource type.

A file, folder, configuration or custom check that applies only to AWS says so: `aws` in its name, or a place under an `aws/` folder.

A comment says why, not what the code already shows. A document links another document instead of restating it.

**Checked by:** the gate (`terraform fmt -check`, TFLint, terraform-docs) and review (layout, naming, comments).

### IAC-02 Pinned versions

Every module and layer sets `required_version`, and gives a version constraint for each provider in `required_providers`. A layer commits its `.terraform.lock.hcl`.

Each lower bound is the first release that ships everything the code uses: every resource, argument and block for a provider, and for Terraform every language and test feature, such as `override_during` in a mock provider. Take it from the release notes, not from the version you happen to run.

Pin every version so that Renovate can raise it, the images and tools a script runs included.

A layer calls a module from this repository at a release: the full commit SHA its release tag points to (`?ref=<sha>`), since a tag can be moved and a SHA can't. A comment directly above the `source` line names the release, with its fields in this order, so update automation can raise the pin, for example `# renovate: datasource=github-tags depName=aws-naming packageName=unique-ag/terraform-modules currentValue=1.0.0`. A layer never calls a module by branch, by a commit that isn't a release, or as a copy kept in another repository. A module never declares a `provider` block; its caller passes the providers in ([low coupling](./DESIGN.md#low-coupling-high-cohesion)).

**Checked by:** the gate (TFLint `terraform_required_version`, `terraform_required_providers`, `terraform_module_pinned_source`) and review (the SHA is the one the named release's tag points to, the lower bounds, Renovate coverage).

### IAC-03 Typed and validated inputs

Every variable has a type and a description. Add a `validation` block for every constraint the type can't express, such as:

- a format (an account ID has 12 digits)
- a set of allowed values
- a range
- a rule between fields

An input with no value that is right for every caller is required, as [explicitness](./DESIGN.md#explicitness) asks. Don't give it a placeholder default such as `000000000000`, a default Region or `unspecified`.

A validation accepts every value AWS accepts and rejects the rest, except where another rule of this standard or the module's own use of the value needs less, such as IAC-06's customer managed keys or a name AWS turns into a lowercase ID that a trust policy matches; the variable's description then says which. Take the format from the service's API reference: IAM names, for example, are unique regardless of case, and a multi-Region KMS key ID starts with `mrk-`.

Terraform skips the right-hand side of `&&` and `||` only from 1.12; earlier releases evaluate both sides, so `var.config == null || var.config.enabled` fails when `var.config` is null. While `required_version` admits a release before 1.12, write the guard as a conditional, which reports errors only from the branch it takes: `var.config == null ? true : var.config.enabled`. Wrapping the condition in `try(..., false)` turns that case into false, not true. Don't wrap a condition in `can()` either: it is true whenever the condition evaluates, even to false.

Expose a module's behaviour as a validated variable instead of hard-coding it inside the module: thresholds, multipliers and the actions a budget or an alarm takes included. The actions a module's own policies allow or deny stay in code, named as IAC-05 asks, so no caller can widen or weaken them. Use the name other modules already use for the same value, not a synonym.

**Checked by:** the gate (`terraform validate`, TFLint `terraform_typed_variables`, and `terraform_documented_variables` for modules), the plan (each environment's values pass the validations) and review (validations that match AWS's formats and guard what can fail, behaviour exposed as variables, defaults, and descriptions in layers).

### IAC-04 No hard-coded accounts or Regions

Account IDs, Regions, organisation, OU and principal IDs, and the ARNs that contain them come from one of three places:

- variables
- data sources such as `aws_caller_identity` and `aws_region`
- values another layer publishes (IAC-08)

A layer sets each of these values once, in its environment's variables.

Some values are fixed by AWS, such as the Region a global service runs in or the account that hosts an AWS-owned registry. Put each one once in a named local, with a comment that says AWS fixes it.

**Checked by:** review.

### IAC-05 Least-privilege IAM in code

Define every IAM role, policy and permission set in code, next to what it grants access to. The same applies to every resource policy and key policy. In each statement that allows access:

- Name the actions. Don't use a `*` or `service:*` action, except in a key policy's administration statement.
- Scope resources to ARNs. An action that doesn't support resource-level permissions, such as `ec2:DescribeInstances`, takes `*` with the conditions it supports. In a key policy or a secret's resource policy, the resource is `*`, which means that key or secret.
- Add the conditions the service supports. A statement for a service principal needs `aws:SourceAccount` or `aws:SourceArn` where the service sends them, so the service can't be used as a confused deputy; where it doesn't, use the control its documentation gives.

A statement that denies, such as the TLS-only deny in IAC-06, may use `*` for actions and resources, since it can only take access away.

A trust policy names its principals. Don't create IAM users or access keys: people sign in through IAM Identity Center, and pipelines federate through OIDC.

**Checked by:** the gate (the checkov and trivy IAM checks, plus the repository's custom checks, such as one that trust policies name their principals) and review.

### IAC-06 Encryption by default

Every resource that stores data is encrypted from creation with a customer managed KMS key for its purpose: data, secrets, logs, metrics or state. Define each key in code, with rotation on and its key policy in code (IAC-05). Where the service accepts only Amazon S3 managed keys, such as a bucket that receives S3 server access logs or Application Load Balancer access logs, use SSE-S3 and record it as an exception.

Traffic to a resource uses TLS only. Where the service supports a resource policy, add one that denies requests whose `aws:SecureTransport` is `false`.

A module turns encryption on by default, and either takes the key as an input or creates it. It has no input that turns encryption off.

**Checked by:** the gate (the checkov and trivy encryption checks) and review (the key for each purpose).

### IAC-07 No secrets in code or state

A secret is any value that grants access by itself, such as a password, an API key, a token or a private key. No secret value is written in code, variable files, examples, outputs or state. Handle a secret in one of three ways, in this order of preference:

1. The service that owns the secret generates and stores it, for example with `manage_master_user_password` on `aws_rds_cluster` and `aws_db_instance`.
2. Terraform passes it through a write-only argument, such as `password_wo`, `master_password_wo`, `secret_string_wo` or `value_wo`, each with its `_wo_version`. The value comes from an ephemeral resource, such as `aws_secretsmanager_random_password`, or from an input variable marked `ephemeral = true`. Write-only and ephemeral values never reach the plan or the state; they need Terraform 1.11 or later.
3. The pipeline that owns the secret creates it outside Terraform, and Terraform refers to it by name only.

Each of these stores its value in state, so don't use it for a secret:

- `random_password` or `random_string` as a managed resource
- `tls_private_key`
- `aws_iam_access_key`
- `secret_string` on a secret version

This rule implements Unique's decision record ADR-007, No Secrets in Terraform State.

**Checked by:** GitHub secret scanning with push protection, which blocks a push that contains a supported secret pattern, within GitHub's scanning limits, and review (code and state).

### IAC-08 Interfaces between layers

A layer owns the resources it defines, and no other layer changes them. A later layer reads what an earlier layer created in one of two ways:

- A singular data source looks the object up by exact name or ID, so a missing object fails the plan.
- The earlier layer publishes the value, either as an output copied into the later layer's variables or as an SSM parameter it writes.

A layer doesn't read another layer's state with `terraform_remote_state`, which would need access to that state.

A module returns as outputs every ID, ARN and name its callers need. Callers never take one apart from an ARN, and neither does a module: when it needs a name or an account ID, it takes that as an input of its own.

A module covers one concern, not one layer ([low coupling, high cohesion](./DESIGN.md#low-coupling-high-cohesion)). A module that writes to a destination others write to as well, such as an account's log group, bucket or alert topic, takes it as an input from the layer that owns it, as the Azure modules take a Log Analytics workspace. A log group that only the module's own function writes to belongs with that function. A setting that applies to a whole account or Region, such as Bedrock's model invocation logging, is optional in a module and takes what it needs as inputs, since only one layer may own it. Before adding a control that covers a whole account, such as a budget, check that no other layer already owns it.

**Checked by:** review.

### IAC-09 Names and tags

Resource names and the required tags come from the naming module, not from random values ([explicitness](./DESIGN.md#explicitness)). Set the required tags once, in the provider's `default_tags`, and not again on each resource. A resource that `default_tags` doesn't reach, such as `aws_autoscaling_group`, takes them from the `aws_default_tags` data source instead of repeating the values.

Some resources make up one capability, such as a role, its policies and the stack set that creates it. Take their names from one shared local, so they carry the same stem.

**Checked by:** review.

### IAC-10 Declarative only

Terraform creates and changes AWS resources. CloudFormation creates only what Terraform needs before it can run, such as a state bucket, or an access role in an account Terraform can't reach yet.

CloudFormation never manages a resource Terraform does. No `local-exec` provisioner or script changes a resource a layer owns; scripts only read or bootstrap.

**Checked by:** review.

### IAC-11 Safe lifecycle

Accounts and resources that hold data set `prevent_destroy`: KMS keys, buckets that hold data, log groups and databases.

A rename or move uses a `moved` block, so the plan shows a move instead of a replacement. A layer adopts an existing resource with an `import` block, since Terraform allows them only in a root configuration, and removes the block once every environment's state has applied it.

Look objects up by exact name with a singular data source. Never turn a failed lookup into a default value that drives `count` or `for_each`.

**Checked by:** review of the code (`prevent_destroy`) and of the plan posted on the pull request (moves, not replacements, and no protected resource deleted with its block).

### IAC-12 Tests for every module

Every module has `terraform test` files under `tests/`. They run without cloud credentials (`command = plan` with `mock_provider`) and include:

- one test for each validation, with `expect_failures`
- one test for each main path through the module

Every module also has an example under `examples/`, which the gate initialises and validates.

**Checked by:** the gate (`terraform test` and the examples) and review (a test for each validation and main path).

### Exceptions

Write a scanner exception at the narrowest scope the scanner supports, in its own syntax, such as `#checkov:skip=<id>:<reason>` or `#trivy:ignore:<id>`. Record it with:

- the rule
- the exact resources
- the reason
- the compensating control
- when to revisit it

A code owner who isn't the author approves each exception. The same applies to a rule here that a layer can't meet.

## How the rules are checked

### The gate

Every repository that holds this code has one required status check, the gatekeeper. It passes only when every check below passes on the merge result.

| Check | What it shows | Rules |
| --- | --- | --- |
| `terraform fmt -check` | The code is formatted | IAC-01 |
| `terraform validate`, on each layer and on each example of a module | The configuration is valid: syntax, references and argument types | IAC-03, IAC-12 |
| TFLint | Variables are typed (and, in modules, documented), versions and module sources are pinned, and nothing declared goes unused | IAC-01, IAC-02, IAC-03 |
| trivy and checkov, with the repository's custom checks | IAM, encryption and other configuration meet the rules | IAC-05, IAC-06 |
| `terraform test` (modules) | Validations and each main path behave as intended | IAC-12 |
| terraform-docs (modules) | Each module's README matches its inputs and outputs | IAC-01 |
| A plan of every affected layer with each environment's variables, posted on the pull request (layers) | What applying the change does, and that each environment's values pass the validations | IAC-03, IAC-11, in review |

trivy fails the gate on a finding at high severity or above, and checkov on any failed check. Secret scanning with push protection runs on every repository, on each push rather than as a pull request check (IAC-07).

### Review

A code owner who isn't the author approves every change, and approves again after any new push.

Before approving, the reviewer reads the plan and checks what the gate can't:

- IAC-01: layout, AWS-only files named as such, comments and documents that don't restate
- IAC-02: the SHA is the one the named release's tag points to, the lower bounds, Renovate coverage
- IAC-03: validations that match AWS's formats and guard what can fail, behaviour exposed as variables, defaults, and descriptions in layers
- IAC-04
- IAC-05: statements the scanners don't cover
- IAC-06: the key for each purpose
- IAC-07: secrets in code and state
- IAC-08 to IAC-11
- IAC-12: a test for each validation and main path
