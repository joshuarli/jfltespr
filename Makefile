TASKS := preflight check images sync native-tools build-virtual-x86_64 boot-virtual-x86_64 build-virtual-armv7 boot-virtual-armv7 \
	kernel-virtual-arm64 build-virtual-arm64 boot-virtual-arm64 probe-virtual-arm64 report-virtual-arm64 \
	build-virtual-arm64-webview boot-virtual-arm64-webview kernel-whyred build-whyred check-whyred rehearse-whyred mesa-whyred \
	build-whyred-webview check-whyred-webview rehearse-whyred-webview build-whyred-mesa check-whyred-mesa \
	kernel-jfltespr build-jfltespr check-jfltespr rehearse-jfltespr probe-virtual-armv7 report-virtual-armv7 bpf-virtual-armv7 userspace-virtual-armv7 apk

.PHONY: $(TASKS)

$(TASKS):
	@sh bootstrap/buildlib-tasks tools/tasks.xsh run $@
