# Frozen HTTP parser baseline

These files preserve the exact compiler seeds and source used by the
historical HTTP parser comparison at revision `cb632ac`. They are
fixtures, not current compiler inputs. The original checksum manifest
is retained and the comparison verifies each seed before executing it.
This public repository starts with a clean Git history, so the benchmark
uses this local fixture instead of fetching a private historical commit.
