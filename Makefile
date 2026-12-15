.PHONY: quality examples

.DEFAULT_GOAL := quality

quality:
	@echo "Running quality checks..."
	@./scripts/tf-docs.sh
	@./scripts/tf-fmt.sh
	@./scripts/examples.sh
	@./scripts/trivy.sh
	@./scripts/known-vulnerable-actions.sh
	@echo "Quality checks completed."

examples:
	@echo "Testing examples..."
	@./scripts/examples.sh "$(path)"
	@echo "Examples completed."
