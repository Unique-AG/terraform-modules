# TFLint for modules/aws-*: every rule of the bundled terraform ruleset, such as module
# structure, naming, typed and documented variables, and pinned versions.
plugin "terraform" {
  enabled = true
  preset  = "all"
}
