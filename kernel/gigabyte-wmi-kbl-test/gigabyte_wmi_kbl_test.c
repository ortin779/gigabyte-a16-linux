// SPDX-License-Identifier: GPL-2.0-only
/*
 * gigabyte_wmi_kbl_test: EXPERIMENT. Writes the keyboard backlight level (EC field KBLL) through
 * the Gigabyte AMW0 WMI "BD" object (ACPI method WMBD, function 0xF6).
 * Safety limits: only function 0xF6, only values 0..3, root-only sysfs file /sys/bus/wmi/devices/<guid>-2/kbl.
 */
#include <linux/module.h>
#include <linux/wmi.h>
#include <linux/acpi.h>
#include <linux/mutex.h>
#include <linux/slab.h>
#include <linux/sysfs.h>

#define GBT_WMBD_GUID "ABBC0F75-8EA1-11D1-00A0-C90629100000"
#define KBLL_FN 0xF6
#define KBLL_MAX 3

static DEFINE_MUTEX(gbt_lock);
static long last_result = -1;

static ssize_t kbl_store(struct device *dev, struct device_attribute *attr, const char *buf, size_t count)
{
	struct wmi_device *wdev = to_wmi_device(dev);
	u8 in_data[4] = { 0 };
	struct acpi_buffer in = { sizeof(in_data), in_data };
	struct acpi_buffer out = { ACPI_ALLOCATE_BUFFER, NULL };
	union acpi_object *obj;
	acpi_status st;
	u32 val;
	int ret;

	ret = kstrtou32(buf, 0, &val);
	if (ret)
		return ret;
	if (val > KBLL_MAX)
		return -ERANGE;
	in_data[0] = val;
	mutex_lock(&gbt_lock);
	st = wmidev_evaluate_method(wdev, 0, KBLL_FN, &in, &out);
	obj = out.pointer;
	last_result = (ACPI_SUCCESS(st) && obj && obj->type == ACPI_TYPE_INTEGER) ? (long)obj->integer.value : -2;
	kfree(obj);
	mutex_unlock(&gbt_lock);
	if (ACPI_FAILURE(st))
		return -EIO;
	dev_info(dev, "KBLL <- %u (method returned %ld)\n", val, last_result);
	return count;
}

static ssize_t kbl_show(struct device *dev, struct device_attribute *attr, char *buf)
{
	return sysfs_emit(buf, "last WMBD(0xF6) return: %ld  (write 0..%d to set)\n", last_result, KBLL_MAX);
}
static DEVICE_ATTR_RW(kbl);

static struct attribute *gbt_attrs[] = { &dev_attr_kbl.attr, NULL };
ATTRIBUTE_GROUPS(gbt);

static int gbt_probe(struct wmi_device *wdev, const void *context)
{
	dev_info(&wdev->dev, "keyboard-light write TEST bound (function 0xF6, values 0..%d only)\n", KBLL_MAX);
	return 0;
}

static const struct wmi_device_id gbt_ids[] = { { .guid_string = GBT_WMBD_GUID }, { } };
MODULE_DEVICE_TABLE(wmi, gbt_ids);

static struct wmi_driver gbt_driver = {
	.driver = { .name = "gigabyte_wmi_kbl_test", .dev_groups = gbt_groups },
	.id_table = gbt_ids,
	.probe = gbt_probe,
};
module_wmi_driver(gbt_driver);

MODULE_DESCRIPTION("Experimental keyboard backlight level write via Gigabyte AMW0 WMI");
MODULE_LICENSE("GPL");
