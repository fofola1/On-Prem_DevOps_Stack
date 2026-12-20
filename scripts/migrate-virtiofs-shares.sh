#!/bin/sh
# Copy VM-local /tank data into the host virtiofs shares once, then move the
# local directories aside so the final mounts do not hide the original files.
set -eu

marker=/var/lib/onprem/virtiofs-shares.migrated
backup_root=/var/lib/onprem/virtiofs-migration-backup
stage=/mnt/onprem-virtiofs
deploy_path=${1:-}

if [ -e "${marker}" ]; then
	exit 0
fi

if [ ! -d /tank ]; then
	echo "/tank is missing on the Cloud Storage VM." >&2
	exit 1
fi

has_files() {
	[ -n "$(find "$1" \( -type f -o -type l \) -print 2>/dev/null | head -n 1)" ]
}

needs_migration=0
for share in immich filebrowser; do
	if has_files "/tank/${share}"; then
		needs_migration=1
	fi
done

mkdir -p "$(dirname "${marker}")"
if [ "${needs_migration}" -eq 0 ]; then
	printf 'No VM-local data to migrate.\n' > "${marker}"
	exit 0
fi

if [ -e "${backup_root}" ]; then
	echo "Migration backup already exists: ${backup_root}. Move it away and rerun." >&2
	exit 1
fi

unmount_stage() {
	for share in immich filebrowser; do
		if grep -qs " ${stage}/${share} " /proc/mounts; then
			umount "${stage}/${share}"
		fi
		rmdir "${stage}/${share}" 2>/dev/null || true
	done
	rmdir "${stage}" 2>/dev/null || true
}

cleanup() {
	unmount_stage >/dev/null 2>&1 || true
}
trap cleanup EXIT
trap 'exit 1' INT TERM

mkdir -p "${stage}"
for share in immich filebrowser; do
	[ -d "/tank/${share}" ] || {
		echo "Missing local storage directory: /tank/${share}" >&2
		exit 1
	}
	mkdir -p "${stage}/${share}"
	if grep -qs " ${stage}/${share} " /proc/mounts; then
		umount "${stage}/${share}"
	fi
	mount -t virtiofs "${share}" "${stage}/${share}"
done

for share in immich filebrowser; do
	if has_files "/tank/${share}" && has_files "${stage}/${share}"; then
		echo "Both /tank/${share} and virtiofs share '${share}' contain files; refusing to overwrite." >&2
		exit 1
	fi
done

if [ -n "${deploy_path}" ] && [ -f "${deploy_path}/compose.yml" ] && command -v docker >/dev/null 2>&1; then
	(cd "${deploy_path}" && docker compose stop)
fi

for share in immich filebrowser; do
	if has_files "/tank/${share}"; then
		rsync -a --numeric-ids "/tank/${share}/" "${stage}/${share}/"
	fi
done

unmount_stage

mkdir -p "$(dirname "${backup_root}")"
mkdir "${backup_root}"
for share in immich filebrowser; do
	mv "/tank/${share}" "${backup_root}/${share}"
	mkdir -m 0755 "/tank/${share}"
done

printf 'Migrated /tank data to virtiofs shares.\n' > "${marker}"
echo "Copied VM-local /tank data to the virtiofs shares; original directories are in ${backup_root}."
