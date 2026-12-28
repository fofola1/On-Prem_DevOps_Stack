#!/usr/bin/env bash
set -euo pipefail

die() {
	echo "::error::$*" >&2
	exit 1
}

: "${PROXMOX_VE_API_TOKEN:?PROXMOX_VE_API_TOKEN is required}"
: "${PROXMOX_HOST:?PROXMOX_HOST is required}"
: "${PROXMOX_DEPLOY_USER:?PROXMOX_DEPLOY_USER is required}"

api_base="https://${PROXMOX_HOST}:8006/api2/json"

mapping_permissions=$(curl --fail --silent --show-error --insecure \
	--get --data-urlencode "path=/mapping/dir" \
	--header "Authorization: PVEAPIToken=${PROXMOX_VE_API_TOKEN}" \
	"${api_base}/access/permissions") ||
	die "Proxmox API token for ${PROXMOX_HOST} could not authenticate. Rerun ./prepare-proxmox.sh and commit the refreshed config/secrets.enc.yaml."

missing_privileges=$(python3 - "${mapping_permissions}" <<'PY'
import json
import sys

permissions = json.loads(sys.argv[1]).get("data", {}).get("/mapping/dir", {})
required = ("Mapping.Audit", "Mapping.Modify", "Mapping.Use")
print(",".join(name for name in required if not permissions.get(name)))
PY
)

if [[ -n "${missing_privileges}" ]]; then
	die "Proxmox API token is missing ${missing_privileges} on /mapping/dir. Rerun ./prepare-proxmox.sh on a machine with root access and commit the refreshed config/secrets.enc.yaml."
fi

virtiofs_enabled=$(yq -r '.cloud_storage.storage.virtiofs_shares // false' config/infra.yaml)
if [[ "${virtiofs_enabled}" != "true" ]]; then
	exit 0
fi

if ! host_report=$(ssh -o BatchMode=yes -o ConnectTimeout=15 -o StrictHostKeyChecking=yes \
	"${PROXMOX_DEPLOY_USER}@${PROXMOX_HOST}" 'bash -s' 2>&1 <<'EOF'
set -euo pipefail
missing=0
for path in /tank/immich /tank/filebrowser /tank/filebrowser/folder /tank/filebrowser/data; do
	if [[ ! -d "${path}" ]]; then
		echo "Missing host directory: ${path}"
		missing=1
	fi
done
if [[ "${missing}" -ne 0 ]]; then
	exit 1
fi
fstype=$(findmnt -no FSTYPE /tank 2>/dev/null || true)
if [[ "${fstype}" != "zfs" ]]; then
	echo "/tank is not mounted from ZFS (found: ${fstype:-nothing})"
	exit 1
fi
EOF
); then
	die "Proxmox host is missing virtiofs prerequisites: ${host_report}. Rerun ./prepare-proxmox.sh on a machine with root access."
fi

if [[ -n "${host_report}" ]]; then
	printf '%s\n' "${host_report}"
fi
