# Sourced by device.sh and upload.sh: writes the App Store Connect API key to a temporary file
# and sets `auth`, the xcodebuild flags that sign with it.
key_dir=$(mktemp -d)
trap 'rm -rf "$key_dir"' EXIT
key="$key_dir/AuthKey_4KFABSU3DP.p8"
if [ -n "${ASC_KEY:-}" ]; then cp "$ASC_KEY" "$key"
else security find-generic-password -s kilo/app-store-connect -w | base64 -d > "$key"; fi
auth=(-allowProvisioningUpdates -authenticationKeyPath "$key" -authenticationKeyID 4KFABSU3DP
  -authenticationKeyIssuerID 4a0639be-4155-4032-9288-988394504474)
