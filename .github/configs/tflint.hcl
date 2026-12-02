# TFLint for the AWS modules (STANDARD.md IAC-01 to IAC-03): every rule of the bundled
# terraform ruleset (structure, naming, typed and documented variables, pinned versions).
plugin "terraform" {
  enabled = true
  preset  = "all"
}
