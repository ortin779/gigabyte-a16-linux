# SPDX-License-Identifier: GPL-2.0-only
obj-m += gigabyte_wmi_probe.o
KDIR ?= /usr/src/kernels/$(shell uname -r)
all:
	$(MAKE) -C $(KDIR) M=$(CURDIR) modules
clean:
	$(MAKE) -C $(KDIR) M=$(CURDIR) clean
