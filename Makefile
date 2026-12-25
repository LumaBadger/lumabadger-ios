.PHONY: verify verify-release install-hooks

verify:
	./scripts/verify.sh

verify-release:
	./scripts/verify-release.sh "$$TAG" "$$RUN_NUMBER"

install-hooks:
	@set -eu; \
	if git config --get core.hooksPath >/dev/null; then \
		echo "Custom core.hooksPath configured. Install scripts/pre-push manually." >&2; exit 1; \
	fi; \
	hook=$$(git rev-parse --git-path hooks/pre-push); \
	if test -L "$$hook" || { test -e "$$hook" && ! grep -Fxq '# LumaBadger managed pre-push' "$$hook"; }; then \
		echo "Keeping existing $$hook. Integrate scripts/pre-push manually." >&2; exit 1; \
	fi; \
	mkdir -p "$$(dirname "$$hook")"; \
	install -m 755 scripts/pre-push "$$hook"; \
	echo "Installed $$hook"
