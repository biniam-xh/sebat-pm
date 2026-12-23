#!/bin/sh
# Make a running Android emulator trust the Avast Web/Mail Shield root, so
# Google sign-in and Firebase work in the emulator with Avast HTTPS scanning
# left ON. Needs a rootable image (google_apis, not google_apis_playstore).
#
# The change lives in memory: re-run after every emulator boot.
#
# Usage (Git Bash): sh scripts/emulator-trust-avast.sh [path/to/avast-root.pem]
# Without an argument the Avast root is exported from the Windows store.
set -eu

ADB="${ADB:-$LOCALAPPDATA/Android/Sdk/platform-tools/adb.exe}"
SERIAL="${ANDROID_SERIAL:-emulator-5554}"
WORK="$(mktemp -d)"
PEM="${1:-$WORK/avast-root.pem}"

if [ ! -f "$PEM" ]; then
  powershell.exe -NoProfile -Command "
    \$s = New-Object System.Security.Cryptography.X509Certificates.X509Store('Root','CurrentUser');
    \$s.Open('ReadOnly');
    \$c = \$s.Certificates | Where-Object Subject -match 'Avast Web/Mail Shield Root' | Sort-Object NotBefore | Select-Object -Last 1;
    if (-not \$c) { Write-Error 'Avast root not found'; exit 1 }
    '-----BEGIN CERTIFICATE-----'; [Convert]::ToBase64String(\$c.RawData, 'InsertLineBreaks'); '-----END CERTIFICATE-----'
  " | tr -d '\r' > "$PEM"
fi

# Android names system CAs by the OpenSSL "old" subject hash.
HASH="$(openssl x509 -inform PEM -subject_hash_old -noout -in "$PEM")"
echo "Avast root hash: $HASH"

"$ADB" -s "$SERIAL" root >/dev/null
"$ADB" -s "$SERIAL" wait-for-device
# MSYS_NO_PATHCONV: stop Git Bash rewriting the device path into a Windows
# path; the local path is passed in Windows form explicitly.
MSYS_NO_PATHCONV=1 "$ADB" -s "$SERIAL" push "$(cygpath -w "$PEM")" "/data/local/tmp/$HASH.0" >/dev/null

"$ADB" -s "$SERIAL" shell sh -s <<EOF
set -e
CERTS=/system/etc/security/cacerts
APEX=/apex/com.android.conscrypt/cacerts

# Copy the current trust store into a tmpfs and add the Avast root.
mkdir -p -m 700 /data/local/tmp/ca-copy
cp \$APEX/* /data/local/tmp/ca-copy/
mount -t tmpfs tmpfs \$CERTS
mv /data/local/tmp/ca-copy/* \$CERTS/
cp /data/local/tmp/$HASH.0 \$CERTS/
chown root:root \$CERTS/*
chmod 644 \$CERTS/*
chcon u:object_r:system_file:s0 \$CERTS/*

# Android 14 reads CAs from the conscrypt APEX: bind the new store over it in
# zygote (future apps) and in every running app's mount namespace.
for Z in \$(pidof zygote) \$(pidof zygote64); do
  nsenter --mount=/proc/\$Z/ns/mnt -- /bin/mount --bind \$CERTS \$APEX
  for P in \$(ps -o PID= -P \$Z); do
    nsenter --mount=/proc/\$P/ns/mnt -- /bin/mount --bind \$CERTS \$APEX 2>/dev/null || true
  done
done
# Check from zygote's view (the adb shell's own namespace is unchanged).
Z=\$(pidof zygote64 || pidof zygote)
echo "Avast root visible to apps: \$(nsenter --mount=/proc/\$Z/ns/mnt -- ls \$APEX | grep -c $HASH)"
EOF

rm -rf "$WORK"
echo "Done. Re-run after each emulator boot."
