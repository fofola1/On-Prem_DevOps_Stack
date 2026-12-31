#!/usr/bin/env bash
# Deploy selected workloads in parallel through the Proxmox jump host.
#
# Usage: deploy-workloads.sh <cloud_storage|monitoring|playground|dns>...
set -euo pipefail

if [[ $# -eq 0 ]]; then
	echo "Usage: $0 <cloud_storage|monitoring|playground|dns>..." >&2
	exit 2
fi

for host in "$@"; do
	case "${host}" in
		cloud_storage | monitoring | playground | dns) ;;
		*)
			echo "Unknown workload: ${host}" >&2
			exit 2
			;;
	esac
done

require_env() {
	local name
	for name in "$@"; do
		if [[ -z "${!name:-}" ]]; then
			echo "Missing required environment variable: ${name}" >&2
			exit 1
		fi
	done
}

test -s ansible/inventory/proxmox.yml
require_env PROXMOX_HOST PROXMOX_DEPLOY_USER
ansible_common_args=(--ssh-common-args="-o ProxyJump=${PROXMOX_DEPLOY_USER}@${PROXMOX_HOST}")

deploy_cloud_storage() {
	require_env CLOUD_STORAGE_HOST_IP CLOUD_STORAGE_GATEWAY \
		CLOUD_STORAGE_BOOTSTRAP_USER CLOUD_STORAGE_DEPLOY_SSH_KEY_FILE
	test -f ansible/cloud-storage.yml
	bash scripts/bootstrap-alpine-deploy.sh \
		"${CLOUD_STORAGE_HOST_IP}" "${CLOUD_STORAGE_GATEWAY}" \
		"Cloud Storage VM" "${PROXMOX_DEPLOY_USER}" "${CLOUD_STORAGE_BOOTSTRAP_USER}"
	ansible cloud_storage_hosts -i ansible/inventory/proxmox.yml \
		-m wait_for_connection -a 'timeout=300' "${ansible_common_args[@]}"
	ansible-playbook -i ansible/inventory/proxmox.yml --limit cloud_storage_hosts \
		"${ansible_common_args[@]}" ansible/cloud-storage.yml
}

deploy_monitoring() {
	require_env MONITORING_HOST_IP
	test -f ansible/monitoring.yml
	bash scripts/wait-for-proxmox-guest-key.sh \
		"${MONITORING_HOST_IP}" "Monitoring LXC" 300
	ansible monitoring_hosts -i ansible/inventory/proxmox.yml \
		-m wait_for_connection -a 'timeout=300' "${ansible_common_args[@]}"
	ansible-playbook -i ansible/inventory/proxmox.yml --limit monitoring_hosts \
		"${ansible_common_args[@]}" ansible/monitoring.yml
}

deploy_playground() {
	require_env PLAYGROUND_HOST_IP
	test -f ansible/playground.yml
	bash scripts/wait-for-proxmox-guest-key.sh \
		"${PLAYGROUND_HOST_IP}" "Playground VM" 300
	ansible playground_hosts -i ansible/inventory/proxmox.yml \
		-m wait_for_connection -a 'timeout=300' "${ansible_common_args[@]}"
	ansible-playbook -i ansible/inventory/proxmox.yml --limit playground_hosts \
		"${ansible_common_args[@]}" ansible/playground.yml
}

deploy_dns() {
	require_env DNS_HOST_IP DNS_BOOTSTRAP_USER CLOUD_STORAGE_GATEWAY \
		CLOUD_STORAGE_DEPLOY_SSH_KEY_FILE
	test -f ansible/dns.yml
	bash scripts/bootstrap-alpine-deploy.sh \
		"${DNS_HOST_IP}" "${CLOUD_STORAGE_GATEWAY}" \
		"DNS VM" "${PROXMOX_DEPLOY_USER}" "${DNS_BOOTSTRAP_USER}"
	ansible dns_hosts -i ansible/inventory/proxmox.yml \
		-m wait_for_connection -a 'timeout=300' "${ansible_common_args[@]}"
	ansible-playbook -i ansible/inventory/proxmox.yml --limit dns_hosts \
		"${ansible_common_args[@]}" ansible/dns.yml
}

run_workload() {
	case "$1" in
		cloud_storage) deploy_cloud_storage ;;
		monitoring) deploy_monitoring ;;
		playground) deploy_playground ;;
		dns) deploy_dns ;;
	esac
}

log_dir=$(mktemp -d "${RUNNER_TEMP:-/tmp}/deploy-workloads.XXXXXX")
trap 'rm -rf "${log_dir}"' EXIT

pids=()
hosts=()
for host in "$@"; do
	(
		set -euo pipefail
		run_workload "${host}"
	) >"${log_dir}/${host}.log" 2>&1 &
	pids+=("$!")
	hosts+=("${host}")
done

status=0
for index in "${!pids[@]}"; do
	host=${hosts[$index]}
	if wait "${pids[$index]}"; then
		result="succeeded"
	else
		result="failed"
		status=1
	fi
	echo "===== ${host}: ${result} ====="
	cat "${log_dir}/${host}.log"
done

exit "${status}"
