# SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
# Included before TESTS is collected, so the standard rules cover these tests.
.DEFAULT_GOAL := all
SRC_test_env             := src/audio/config.cpp
SRC_test_lm_layer        :=
SRC_test_ccs_independent :=
SRC_test_entry_key       :=

.PHONY: check-local run-test_touch_split run-test_session_touch
check: check-local
check-local: run-test_touch_split run-test_session_touch

# Both variants bind UDP 30599: serialize them even under make -j.
run-test_touch_split: run-test_touch
	@cd $(ROOT) && TOUCH_SPLIT=1 tests/$(OUT)/test_touch > tests/$(OUT)/test_touch_split.log 2>&1 \
	  && echo "[PASS] test_touch (split)" || { tail -20 tests/$(OUT)/test_touch_split.log; exit 1; }

run-test_session_touch: $(OUT)/test_session_lifecycle
	@cd $(ROOT) && NBT_TOUCH_FWD=1 tests/$(OUT)/test_session_lifecycle > tests/$(OUT)/test_session_touch.log 2>&1 \
	  && echo "[PASS] test_session_lifecycle (touch)" || { tail -20 tests/$(OUT)/test_session_touch.log; exit 1; }

# The upstream Python test writes its log into OUT, including on a clean tree.
run-test_media_payload: | $(OUT)
