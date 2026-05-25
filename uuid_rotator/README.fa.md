# Xray UUID Rotator v2

این پروژه UUID کلاینت‌های 3x-ui را فقط وقتی عوض می‌کند که حجم واقعا تمام شده باشد، از چند بار عوض شدن UUID در یک دوره مصرف جلوگیری می‌کند و بعد از تغییر موفق، Xray را ریستارت می‌کند.

[English README](README.md)

## تغییرات نسخه 2

- تمام متن پروژه به انگلیسی تبدیل شده است.
- تعویض UUID به صورت پیش‌فرض فقط بعد از اتمام واقعی حجم انجام می‌شود.
- یک کلاینت برای یک دوره مصرف، چند بار پشت سر هم تعویض نمی‌شود.
- تمدید یا ریست شدن حجم به صورت خودکار تشخیص داده می‌شود.
- بعد از تغییر موفق UUID، سرویس Xray ریستارت می‌شود.
- اسکریپت نصب از طریق لینک مستقیم GitHub Raw قابل اجراست.

## پیش‌نیازها

- سرور لینوکسی با `systemd`
- Python 3
- آدرس پنل 3x-ui به همراه نام کاربری و رمز عبور
- سرویس Xray که با `systemctl` مدیریت می‌شود. نام پیش‌فرض سرویس: `xray`

## نصب مستقیم از GitHub

این دستور را اجرا کنید:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/schmi7zz/xray_uuid_rotator/main/install.sh)
```

این نصب‌کننده فایل‌های `uuid_rotator.py` و `uuid_rotator.service` و `requirements.txt` را مستقیم از GitHub می‌گیرد، اطلاعات پنل را می‌پرسد، فایل تنظیمات را می‌سازد و سرویس را اجرا می‌کند.

اگر برنچ اصلی شما `main` نیست، لینک را با برنچ درست جایگزین کنید.

## نصب دستی

1. این ریپو را دانلود یا کلون کنید.
2. وابستگی پایتون را نصب کنید:

```bash
python3 -m pip install -r requirements.txt
```

3. پوشه‌های لازم را بسازید:

```bash
sudo mkdir -p /opt/uuid_rotator /etc/uuid_rotator /var/lib/uuid_rotator
```

4. فایل اسکریپت و سرویس را کپی کنید:

```bash
sudo cp uuid_rotator.py /opt/uuid_rotator/uuid_rotator.py
sudo chmod +x /opt/uuid_rotator/uuid_rotator.py
sudo cp uuid_rotator.service /etc/systemd/system/uuid_rotator.service
```

5. فایل تنظیمات را بسازید:

```json
{
  "panel_url": "https://panel.example.com:2053",
  "username": "admin",
  "password": "your-password",
  "check_interval": 300,
  "threshold": 1.0,
  "verify_ssl": false,
  "rotate_on_depletion_only": true,
  "restart_xray": true,
  "xray_service": "xray",
  "request_timeout": 20
}
```

این فایل را در این مسیر ذخیره کنید:

```bash
sudo nano /etc/uuid_rotator/config.json
```

6. سرویس را فعال و اجرا کنید:

```bash
sudo systemctl daemon-reload
sudo systemctl enable uuid_rotator
sudo systemctl restart uuid_rotator
```

## روش کار

- اسکریپت وارد پنل 3x-ui می‌شود و همه inbounds را می‌خواند.
- مصرف هر کلاینت با سقف حجم آن بررسی می‌شود.
- به صورت پیش‌فرض فقط وقتی `used >= total` باشد UUID عوض می‌شود.
- فایل state از تعویض تکراری UUID در همان دوره مصرف جلوگیری می‌کند.
- اگر حجم تمدید شود یا مصرف از اول شروع شود، قفل آن کلاینت خودکار باز می‌شود.
- بعد از یک یا چند تغییر موفق UUID، سرویس Xray ریستارت می‌شود.

## مسیر فایل‌ها

- اسکریپت: `/opt/uuid_rotator/uuid_rotator.py`
- تنظیمات: `/etc/uuid_rotator/config.json`
- تاریخچه: `/var/lib/uuid_rotator/history.json`
- وضعیت: `/var/lib/uuid_rotator/state.json`
- لاگ: `/var/log/uuid_rotator.log`
- سرویس: `uuid_rotator.service`

## دستورات سرویس

```bash
sudo systemctl status uuid_rotator
sudo journalctl -u uuid_rotator -f
sudo systemctl restart uuid_rotator
sudo systemctl stop uuid_rotator
```

## حذف

با استفاده از فایل نصب:

```bash
sudo bash install.sh uninstall
```

یا مستقیم از GitHub:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/schmi7zz/xray_uuid_rotator/main/install.sh) uninstall
```

## نکات

- نصب مستقیم از GitHub فقط وقتی کار می‌کند که ریپو و برنچ مورد نظر به صورت عمومی در دسترس باشند.
- اگر نام سرویس Xray شما چیز دیگری است، مقدار `xray_service` را در فایل تنظیمات تغییر دهید.
- UUID قدیم و جدید به صورت کامل در تاریخچه و لاگ ثبت می‌شوند.

## لایسنس

این پروژه با لایسنس MIT منتشر می‌شود. فایل [`LICENSE`](LICENSE) را ببینید.

## تلگرام

- کانال: [@schmitzws](https://t.me/schmitzws)
- ارتباط: [@schmi7zz](https://t.me/schmi7zz)
