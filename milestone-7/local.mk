# SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
# Fork-only additions. Extend upstream targets rather than replacing their lists.
.DEFAULT_GOAL := all

LOCAL_RHMI_SRCS := rhmiapp/home_shortcut.cpp rhmiapp/home_visibility.cpp rhmiapp/home_selection.cpp

.PHONY: all-local clean-local
all: all-local
all-local: test_lm_layer

test_lm_layer: tests/test_lm_layer.cpp src/lm_layer.hpp src/lm_geometry.hpp
	$(CXX) $(CXXFLAGS) -o $@ tests/test_lm_layer.cpp -lang-c++

$(CLUSTER_OBJECTS)/src/main.o: src/local_build.hpp
$(CLUSTER_OBJECTS)/src/video_manager.o: src/lm_layer.hpp src/lm_geometry.hpp
$(CLUSTER_OUT)/libNbtAad.so: $(LOCAL_RHMI_SRCS) rhmiapp/home_shortcut.hpp rhmiapp/home_visibility.hpp rhmiapp/home_selection.hpp rhmiapp/settings_watch.hpp src/nbt_paths.hpp src/local_build.hpp src/lm_layer.hpp src/lm_geometry.hpp

clean: clean-local
clean-local:
	rm -f test_lm_layer rhmiapp/libNbtAad.so
