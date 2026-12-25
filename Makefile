TASKS := preflight check images sync native-tools build-virtual-x86_64 boot-virtual-x86_64 build-virtual-armv7 boot-virtual-armv7 \
	kernel-jfltespr build-jfltespr probe-virtual-armv7 bpf-virtual-armv7 userspace-virtual-armv7 apk

.PHONY: $(TASKS)

$(TASKS):
	@sh bootstrap/buildlib-tasks tools/tasks.xsh run $@
