package packerfactory

import (
	"errors"
	"strings"
	"testing"
)

func TestResolveProvisioningMode_IsolatesCloudInitFromAutoinstall(t *testing.T) {
	ubuntuProf := distroProfile{packageManager: "apt", usesCloudInitAutoinstall: true}
	rockyProf := distroProfile{packageManager: "dnf", usesCloudInitUserData: true}
	rhelProf := distroProfile{packageManager: "dnf"}

	cases := []struct {
		name    string
		spec    ImageSpec
		profile distroProfile
		want    provisioningMode
	}{
		{
			name:    "ubuntu iso uses autoinstall",
			spec:    ImageSpec{Stage: StageDistro, OS: OSSpec{Distro: "ubuntu"}},
			profile: ubuntuProf,
			want:    modeAutoinstall,
		},
		{
			name:    "rocky disk image uses cloud-init disk",
			spec:    ImageSpec{Stage: StageDistro, OS: OSSpec{Distro: "rocky", DiskImage: true}},
			profile: rockyProf,
			want:    modeCloudInitDisk,
		},
		{
			name:    "rhel iso uses none",
			spec:    ImageSpec{Stage: StageDistro, OS: OSSpec{Distro: "rhel"}},
			profile: rhelProf,
			want:    modeNone,
		},
		{
			name:    "rocky services stage retains cloud-init user-data",
			spec:    ImageSpec{Stage: StageServices, OS: OSSpec{Distro: "rocky"}},
			profile: rockyProf,
			want:    modeCloudInitDisk,
		},
		{
			name:    "ubuntu services stage uses none",
			spec:    ImageSpec{Stage: StageServices, OS: OSSpec{Distro: "ubuntu"}},
			profile: ubuntuProf,
			want:    modeNone,
		},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			if got := resolveProvisioningMode(tc.spec, tc.profile); got != tc.want {
				t.Errorf("resolveProvisioningMode() = %q, want %q", got, tc.want)
			}
		})
	}
}

func TestResolveBootCommand_SkipsCloudInitDiskImages(t *testing.T) {
	ubuntuProf := distroProfile{packageManager: "apt", usesCloudInitAutoinstall: true, bootCommand: []string{"default"}}
	if got := resolveBootCommand(ImageSpec{Stage: StageDistro, OS: OSSpec{BootCommand: []string{"custom"}}}, ubuntuProf, modeAutoinstall); strings.Join(got, ",") != "custom" {
		t.Errorf("custom boot command = %v, want [custom]", got)
	}
	if got := resolveBootCommand(ImageSpec{Stage: StageDistro}, ubuntuProf, modeAutoinstall); strings.Join(got, ",") != "default" {
		t.Errorf("default boot command = %v, want [default]", got)
	}
	if got := resolveBootCommand(ImageSpec{Stage: StageDistro, OS: OSSpec{BootCommand: []string{"ignored"}}}, ubuntuProf, modeCloudInitDisk); len(got) != 0 {
		t.Errorf("cloud-init disk boot command = %v, want empty", got)
	}
	if got := resolveBootCommand(ImageSpec{Stage: StageServices}, ubuntuProf, modeNone); len(got) != 0 {
		t.Errorf("services boot command = %v, want empty", got)
	}
}

func TestSelectTemplateAssetDirs_SeparatesCloudInitFromHTTP(t *testing.T) {
	gotCloud := selectTemplateAssetDirs(modeCloudInitDisk)
	if len(gotCloud) != 1 || gotCloud[0] != "templates/cloud-init" {
		t.Errorf("selectTemplateAssetDirs(cloud-init-disk) = %v, want [templates/cloud-init]", gotCloud)
	}
	gotAuto := selectTemplateAssetDirs(modeAutoinstall)
	if len(gotAuto) != 1 || gotAuto[0] != "templates/http" {
		t.Errorf("selectTemplateAssetDirs(autoinstall) = %v, want [templates/http]", gotAuto)
	}
}

func TestLookupDistroProfile_KeepsDistrosDistinct(t *testing.T) {
	rocky, err := lookupDistroProfile("rocky")
	if err != nil || rocky.packageManager != "dnf" || rocky.usesCloudInitAutoinstall {
		t.Errorf("lookupDistroProfile(rocky) = (%+v, %v), want dnf without autoinstall", rocky, err)
	}
	rhel, err := lookupDistroProfile("rhel")
	if err != nil || rhel.packageManager != "dnf" || rhel.usesCloudInitAutoinstall {
		t.Errorf("lookupDistroProfile(rhel) = (%+v, %v), want dnf without autoinstall", rhel, err)
	}
	if _, err := lookupDistroProfile("archlinux"); !errors.Is(err, ErrInvalidImageSpec) {
		t.Errorf("lookupDistroProfile(archlinux) error = %v, want ErrInvalidImageSpec", err)
	}
	if _, err := lookupPackageManagerInline("pacman"); !errors.Is(err, ErrInvalidImageSpec) {
		t.Errorf("lookupPackageManagerInline(pacman) error = %v, want ErrInvalidImageSpec", err)
	}
}
