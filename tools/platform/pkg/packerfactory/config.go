package packerfactory

import "fmt"

type distroProfile struct {
	packageManager           string
	usesCloudInitAutoinstall bool
	usesCloudInitUserData    bool
	bootCommand              []string
}

var (
	distroDefaults = map[string]distroProfile{
		"ubuntu": {
			packageManager:           "apt",
			usesCloudInitAutoinstall: true,
			bootCommand: []string{
				"<wait2s>", "e<wait>", "<down><down><down><end>",
				" autoinstall ds=nocloud;", "<f10>",
			},
		},
		"fedora": {packageManager: "dnf"},
		"rhel":   {packageManager: "dnf"},
		"rocky":  {packageManager: "dnf", usesCloudInitUserData: true},
	}

	packageManagerInline = map[string][]string{
		"apt": {
			"/usr/bin/cloud-init status --wait",
			"UBUNTU_CODENAME=$(lsb_release -cs)",
			`echo "Detected Ubuntu Codename: $UBUNTU_CODENAME"`,
			"rm -f /etc/apt/sources.list.d/ubuntu.sources",
			`echo "deb http://archive.ubuntu.com/ubuntu ${UBUNTU_CODENAME} main restricted universe multiverse" | tee /etc/apt/sources.list`,
			`echo "deb http://archive.ubuntu.com/ubuntu ${UBUNTU_CODENAME}-updates main restricted universe multiverse" | tee -a /etc/apt/sources.list`,
			`echo "deb http://archive.ubuntu.com/ubuntu ${UBUNTU_CODENAME}-backports main restricted universe multiverse" | tee -a /etc/apt/sources.list`,
			`echo "deb http://security.ubuntu.com/ubuntu ${UBUNTU_CODENAME}-security main restricted universe multiverse" | tee -a /etc/apt/sources.list`,
			"apt-get update",
			"apt-get dist-upgrade -y",
			"apt-get autoremove -y",
			"apt-get clean",
			"apt-get install -y openssh-sftp-server",
			"systemctl restart ssh",
		},
		"dnf": {
			"/usr/bin/cloud-init status --wait",
			"dnf upgrade -y",
			"dnf clean all",
			"systemctl restart sshd",
		},
	}
)

func lookupDistroProfile(distro string) (distroProfile, error) {
	def, ok := distroDefaults[distro]
	if !ok {
		return distroProfile{}, fmt.Errorf("%w: unsupported distro %q", ErrInvalidImageSpec, distro)
	}
	return def, nil
}

func lookupPackageManagerInline(pkgMgr string) ([]string, error) {
	inline, ok := packageManagerInline[pkgMgr]
	if !ok {
		return nil, fmt.Errorf("%w: unsupported package_manager %q", ErrInvalidImageSpec, pkgMgr)
	}
	return inline, nil
}

func resolveDistroProfile(osSpec OSSpec) (distroProfile, []string, error) {
	def, err := lookupDistroProfile(osSpec.Distro)
	if err != nil {
		return distroProfile{}, nil, err
	}
	pkgMgr := osSpec.PackageManager
	if pkgMgr == "" {
		pkgMgr = def.packageManager
	}
	inline, err := lookupPackageManagerInline(pkgMgr)
	if err != nil {
		return distroProfile{}, nil, err
	}
	return def, inline, nil
}
