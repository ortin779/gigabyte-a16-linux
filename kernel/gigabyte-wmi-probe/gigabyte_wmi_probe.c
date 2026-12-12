// SPDX-License-Identifier: GPL-2.0-only
/*
 * gigabyte_wmi_probe: READ-ONLY probe of the Gigabyte AMW0 WMI interface (object "BC" -> ACPI method WMBC)
 * on the GAMING A16 3VH. Exposes /sys/bus/wmi/devices/<guid>-1/fn (root only):
 *   echo 0xF6 > fn   select a function id (only the allowlist below is accepted)
 *   cat fn           call WMBC(0, id, 0) and print the value
 * Every allowlisted function is a plain "Return (<EC field>)" in the DSDT. Nothing here can write to the firmware.
 */
#include <linux/module.h>
#include <linux/wmi.h>
#include <linux/acpi.h>
#include <linux/mutex.h>
#include <linux/slab.h>
#include <linux/sysfs.h>

#define GBT_WMBC_GUID "ABBC0F6F-8EA1-11D1-00A0-C90629100000"

/* 0xF6 KBLL keyboard backlight, 0xE1 CTMP, 0xE2/0xE3 SKTC temps, 0xE4/0xE5 RPM1/RPM2 fan rpm, 0xEF LIDF */
static const u32 allowed[] = { 0xF6, 0xE1, 0xE2, 0xE3, 0xE4, 0xE5, 0xEF };

struct gbt_probe {
	struct mutex lock;
	u32 id;
};

static bool id_allowed(u32 id)
{
	int i;

	for (i = 0; i < ARRAY_SIZE(allowed); i++)
		if (allowed[i] == id)
			return true;
	return false;
}

static ssize_t fn_store(struct device *dev, struct device_attribute *attr, const char *buf, size_t count)
{
	struct gbt_probe *p = dev_get_drvdata(dev);
	u32 id;
	int ret;

	ret = kstrtou32(buf, 0, &id);
	if (ret)
		return ret;
	if (!id_allowed(id))
		return -EPERM;
	mutex_lock(&p->lock);
	p->id = id;
	mutex_unlock(&p->lock);
	return count;
}

static ssize_t fn_show(struct device *dev, struct device_attribute *attr, char *buf)
{
	struct gbt_probe *p = dev_get_drvdata(dev);
	struct wmi_device *wdev = to_wmi_device(dev);
	u8 in_data[4] = { 0 };
	struct acpi_buffer in = { sizeof(in_data), in_data };
	struct acpi_buffer out = { ACPI_ALLOCATE_BUFFER, NULL };
	union acpi_object *obj;
	acpi_status st;
	u32 id;
	u64 val = 0;
	int i;

	mutex_lock(&p->lock);
	id = p->id;
	if (!id_allowed(id)) {		/* defence in depth */
		mutex_unlock(&p->lock);
		return -EPERM;
	}
	st = wmidev_evaluate_method(wdev, 0, id, &in, &out);
	mutex_unlock(&p->lock);
	if (ACPI_FAILURE(st))
		return -EIO;
	obj = out.pointer;
	if (!obj)
		return -ENODATA;
	if (obj->type == ACPI_TYPE_INTEGER) {
		val = obj->integer.value;
	} else if (obj->type == ACPI_TYPE_BUFFER && obj->buffer.length >= 1) {
		for (i = 0; i < min_t(u32, obj->buffer.length, 8); i++)
			val |= (u64)obj->buffer.pointer[i] << (8 * i);
	} else {
		kfree(obj);
		return -EPROTO;
	}
	kfree(obj);
	return sysfs_emit(buf, "id=0x%02x value=%llu (0x%llx)\n", id, val, val);
}
static DEVICE_ATTR_RW(fn);

static struct attribute *gbt_attrs[] = { &dev_attr_fn.attr, NULL };
ATTRIBUTE_GROUPS(gbt);

static int gbt_probe_probe(struct wmi_device *wdev, const void *context)
{
	struct gbt_probe *p = devm_kzalloc(&wdev->dev, sizeof(*p), GFP_KERNEL);

	if (!p)
		return -ENOMEM;
	mutex_init(&p->lock);
	p->id = 0xF6;
	dev_set_drvdata(&wdev->dev, p);
	dev_info(&wdev->dev, "read-only Gigabyte WMI probe bound (allowed ids: 0xF6 0xE1-0xE5 0xEF)\n");
	return 0;
}

static const struct wmi_device_id gbt_ids[] = { { .guid_string = GBT_WMBC_GUID }, { } };
MODULE_DEVICE_TABLE(wmi, gbt_ids);

static struct wmi_driver gbt_driver = {
	.driver = { .name = "gigabyte_wmi_probe", .dev_groups = gbt_groups },
	.id_table = gbt_ids,
	.probe = gbt_probe_probe,
};
module_wmi_driver(gbt_driver);

MODULE_DESCRIPTION("Read-only probe of the Gigabyte AMW0 WMI interface");
MODULE_LICENSE("GPL");
