#!/usr/bin/env bash
#
# Run all unit and integration tests for mobile-agy-kit
#

set -euo pipefail

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo ">>> Running brain-remind unit tests..."
python3 -m unittest discover -s "${TESTS_DIR}" -p "test_*.py" -v

echo ""
echo ">>> Running CLI & setup integration tests..."
"${TESTS_DIR}/test_cli_integration.sh"

echo ""
echo "✅ All mobile-agy-kit tests passed!"
