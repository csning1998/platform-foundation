#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"

export PATH="${HOME}/.local/bin:${PATH}"

readonly cli_module="platform"
readonly -a cli_binaries=(
    platform
)
readonly sonar_project_key="csning1998-lab-platform-engineering-lab-platform-foundation"
readonly sonar_token_path="parent-group-governance/sonarqube/ci-analysis-bot"
readonly sonar_token_field="sonarqube_ci_token"
readonly scanner_image="docker.io/sonarsource/sonar-scanner-cli:12.1.0.3225_8.0.1"

readonly sonar_host_url="${SONAR_HOST_URL:-http://127.0.0.1:9000}"

gofmt -w tools
(cd tools/"${cli_module}" && golangci-lint run -c ../../.gitlab/golangci.yml ./...)

go test -C tools/"${cli_module}" -race -count=1 -coverprofile=coverage.out ./...

# Evaluating proxy_env inside a subshell prevents Bastion Vault variables from leaking into the build shell.
if ! command -v vault-proxy-env >/dev/null; then
    echo "vault-proxy-env is missing, run the first menu item of ./governance in parent-group-governance" >&2
    exit 1
fi
proxy_env=$(vault-proxy-env credential-distributor-platform-foundation)
sonar_token=$(eval "${proxy_env}" && vault kv get -mount=secret -field="${sonar_token_field}" "${sonar_token_path}")
unset proxy_env

# Traps remove the scanner container on every exit path because the container environment stores SONAR_TOKEN.
scanner=""
remove_scanner() { if [ -n "${scanner}" ]; then podman rm -f "${scanner}" >/dev/null 2>&1 || true; scanner=""; fi; }
trap 'remove_scanner' EXIT
trap 'remove_scanner; exit 130' INT TERM
scanner=$(SONAR_TOKEN="${sonar_token}" podman create --network host \
    -e SONAR_HOST_URL="${sonar_host_url}" \
    -e SONAR_TOKEN \
    -e SONAR_SCANNER_OPTS="-Dsonar.projectKey=${sonar_project_key} -Dsonar.projectBaseDir=/usr/src -Dsonar.qualitygate.wait=true" \
    "${scanner_image}")
# Copying tracked files via podman cp avoids host bind mounts under SELinux enforcing mode and excludes ignored directories.
{
    git ls-files -z --cached --others --exclude-standard -- tools terraform ansible packer selinux sonar-project.properties .gitignore
    printf '%s\0' .git
    for report in tools/${cli_module}/coverage.out; do
        if [ -e "${report}" ]; then printf '%s\0' "${report}"; fi
    done
} | tar -c --null --ignore-failed-read -T - | podman cp - "${scanner}:/usr/src"
podman start --attach "${scanner}"
remove_scanner

# Go 1.27 or later is required to verify the Vault Proxy ML-DSA-87 certificate chain.
# Pinning GOTOOLCHAIN at build time avoids breaking golangci-lint built with Go 1.26.
readonly build_toolchain="go1.27.2"
for binary in "${cli_binaries[@]}"; do
    GOTOOLCHAIN="${build_toolchain}" CGO_ENABLED=1 go build -C tools/"${cli_module}" -trimpath -ldflags='-s -w' -o ../../"${binary}" ./cmd/"${binary}"
    built_go="$(go version "${binary}" | awk '{print $2}')"
    if [ "${built_go}" != "${build_toolchain}" ]; then
        echo "unexpected Go toolchain in ${binary}: got ${built_go}, want ${build_toolchain}" >&2
        exit 1
    fi
    echo "built: $(pwd)/${binary} (${built_go})"
done
