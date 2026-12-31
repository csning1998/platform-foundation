package operatorops

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"os/user"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"strings"

	"github.com/hashicorp/hcl/v2"
	"github.com/hashicorp/hcl/v2/hclparse"
	"github.com/hashicorp/hcl/v2/hclsyntax"
	"github.com/zclconf/go-cty/cty"
)

const DefaultWrapperDir = "/usr/local/bin"

const JWTEnvKey = "TERRAFORM_VAULT_AUTH_JWT"

const SubjectLocal = "terraform_operator_subject"

var (
	ErrInvalidOperatorSubject = errors.New("operatorops: terraform_operator_subject MUST be one object literal of string literals service and component")
	ErrWrapperMissing         = errors.New("operatorops: JWT-SVID wrapper is missing, apply provision-spire-parent first")
	ErrJWTMissing             = errors.New("operatorops: wrapper output lacks a jwt field")
	ErrInvalidOwnerUser       = errors.New("operatorops: unix username cannot derive a valid owner code")
)

type OperatorSubject struct {
	Service   string
	Component string
}

type Config struct {
	WrapperDir string
	OwnerCode  string
}

type Invocation struct {
	Path       string
	Args       []string
	Env        []string
	Subject    OperatorSubject
	HasSubject bool
}

type subjectDeclaration struct {
	file string
	expr hclsyntax.Expression
}

// ReadOperatorSubject parses terraform_operator_subject statically because dynamic HCL evaluation requires initialized remote state.
func ReadOperatorSubject(layerDir string) (OperatorSubject, bool, error) {
	files, err := filepath.Glob(filepath.Join(layerDir, "*.tf"))
	if err != nil {
		return OperatorSubject{}, false, fmt.Errorf("operatorops: list %s: %w", layerDir, err)
	}

	parser := hclparse.NewParser()
	var declarations []subjectDeclaration
	for _, file := range files {
		found, err := findSubjectDeclarations(parser, file)
		if err != nil {
			return OperatorSubject{}, false, err
		}
		declarations = append(declarations, found...)
	}

	switch len(declarations) {
	case 0:
		return OperatorSubject{}, false, nil
	case 1:
		subject, err := decodeOperatorSubject(declarations[0].expr)
		if err != nil {
			return OperatorSubject{}, false, fmt.Errorf("%w: %s: %s", ErrInvalidOperatorSubject, declarations[0].file, err)
		}
		return subject, true, nil
	default:
		return OperatorSubject{}, false, fmt.Errorf("%w: %s declares it again", ErrInvalidOperatorSubject, declarations[1].file)
	}
}

func findSubjectDeclarations(parser *hclparse.Parser, file string) ([]subjectDeclaration, error) {
	parsed, diags := parser.ParseHCLFile(file)
	if diags.HasErrors() {
		return nil, fmt.Errorf("operatorops: parse %s: %w", file, diags)
	}
	body, ok := parsed.Body.(*hclsyntax.Body)
	if !ok {
		return nil, fmt.Errorf("operatorops: %s is not native HCL syntax", file)
	}
	var declarations []subjectDeclaration
	for _, block := range body.Blocks {
		attr, ok := block.Body.Attributes[SubjectLocal]
		if block.Type == "locals" && ok {
			declarations = append(declarations, subjectDeclaration{file: file, expr: attr.Expr})
		}
	}
	return declarations, nil
}

func decodeOperatorSubject(expr hclsyntax.Expression) (OperatorSubject, error) {
	object, ok := expr.(*hclsyntax.ObjectConsExpr)
	if !ok {
		return OperatorSubject{}, errors.New("the value is not an object")
	}
	fields := map[string]string{}
	for _, item := range object.Items {
		key := hcl.ExprAsKeyword(item.KeyExpr)
		// Passing a nil evaluation context rejects variable references and function calls, restricting values to literals.
		value, diags := item.ValueExpr.Value(nil)
		if diags.HasErrors() || value.Type() != cty.String || value.IsNull() || value.AsString() == "" {
			return OperatorSubject{}, fmt.Errorf("field %q is not a non-empty string literal", key)
		}
		if _, exists := fields[key]; exists {
			return OperatorSubject{}, fmt.Errorf("field %q repeats", key)
		}
		fields[key] = value.AsString()
	}
	service, hasService := fields["service"]
	component, hasComponent := fields["component"]
	if len(fields) != 2 || !hasService || !hasComponent {
		return OperatorSubject{}, errors.New("the object MUST contain exactly the fields service and component")
	}
	return OperatorSubject{Service: service, Component: component}, nil
}

var ownerCodeRe = regexp.MustCompile("^[a-z0-9]+(-[a-z0-9]+)*$")

func ResolveOwnerFromUser(username string) (string, error) {
	owner := username
	switch {
	case strings.HasPrefix(owner, "operator-"):
		owner = strings.TrimPrefix(owner, "operator-")
	case strings.HasPrefix(owner, "op-"):
		owner = strings.TrimPrefix(owner, "op-")
	}
	if !ownerCodeRe.MatchString(owner) {
		return "", fmt.Errorf("%w: %q", ErrInvalidOwnerUser, username)
	}
	return owner, nil
}

func CurrentOwnerCode() (string, error) {
	u, err := user.Current()
	if err != nil {
		return "", fmt.Errorf("operatorops: lookup current unix user: %w", err)
	}
	return ResolveOwnerFromUser(u.Username)
}

func FormatOperatorSPIFFEPath(ownerCode string, subject OperatorSubject) string {
	return "/" + ownerCode + "/terraform-operator/" + subject.Service + "/" + subject.Component
}

func ResolveWrapperPath(cfg Config, _ OperatorSubject) string {
	return filepath.Join(cfg.WrapperDir, "spire-fetch-"+cfg.OwnerCode)
}

// FetchJWT excludes wrapper stdout from returned errors, preventing raw JWT-SVID tokens from leaking into logs on parse failures.
func FetchJWT(ctx context.Context, wrapperPath string, args ...string) (string, error) {
	info, err := os.Stat(wrapperPath)
	if err != nil || info.IsDir() || info.Mode().Perm()&0o111 == 0 {
		return "", fmt.Errorf("%w: %s", ErrWrapperMissing, wrapperPath)
	}

	var stdout, stderr bytes.Buffer
	cmd := exec.CommandContext(ctx, wrapperPath, args...)
	cmd.Stdout, cmd.Stderr = &stdout, &stderr
	err = cmd.Run()
	if err != nil {
		return "", fmt.Errorf("operatorops: run %s: %w: %s", wrapperPath, err, strings.TrimSpace(stderr.String()))
	}

	if len(bytes.TrimSpace(stdout.Bytes())) == 0 {
		return "", fmt.Errorf("%w: %s printed nothing", ErrJWTMissing, wrapperPath)
	}
	var output struct {
		JWT *string `json:"jwt"`
	}
	err = json.Unmarshal(stdout.Bytes(), &output)
	if err != nil {
		return "", fmt.Errorf("operatorops: parse the output of %s: %w", wrapperPath, err)
	}
	if output.JWT == nil || *output.JWT == "" {
		return "", fmt.Errorf("%w: %s", ErrJWTMissing, wrapperPath)
	}
	return *output.JWT, nil
}

func BuildTerraformEnv(base []string, jwt string) []string {
	return append(removeJWTEnv(base), JWTEnvKey+"="+jwt)
}

func removeJWTEnv(base []string) []string {
	return slices.DeleteFunc(slices.Clone(base), func(kv string) bool {
		return strings.HasPrefix(kv, JWTEnvKey+"=")
	})
}

// IsDestroyInvocation reports whether terraform args execute a destructive apply or destroy command.
func IsDestroyInvocation(args []string) bool {
	subcmd, rest := findTerraformSubcommand(args)
	if hasHelpFlag(rest) {
		return false
	}
	switch subcmd {
	case "destroy":
		return true
	case "apply":
		return hasDestroyFlag(rest)
	default:
		return false
	}
}

func findTerraformSubcommand(args []string) (string, []string) {
	for i := 0; i < len(args); i++ {
		arg := args[i]
		if arg == "--" {
			return "", nil
		}
		if arg == "-chdir" {
			i++
			continue
		}
		switch arg {
		case "-h", "-help", "--help", "-v", "-version", "--version":
			return "", nil
		}
		if strings.HasPrefix(arg, "-") {
			continue
		}
		return arg, args[i+1:]
	}
	return "", nil
}

func hasHelpFlag(args []string) bool {
	for _, arg := range args {
		switch arg {
		case "--":
			return false
		case "-h", "-help", "--help":
			return true
		}
	}
	return false
}

func hasDestroyFlag(args []string) bool {
	destroy := false
	for _, arg := range args {
		if arg == "--" {
			return destroy
		}
		if arg == "-destroy" || arg == "--destroy" {
			destroy = true
			continue
		}
		if raw, ok := cutDestroyFlagValue(arg); ok {
			if parsed, err := strconv.ParseBool(raw); err == nil {
				destroy = parsed
			}
		}
	}
	return destroy
}

func cutDestroyFlagValue(arg string) (string, bool) {
	if raw, ok := strings.CutPrefix(arg, "-destroy="); ok {
		return raw, true
	}
	return strings.CutPrefix(arg, "--destroy=")
}

// PrepareTerraform resolves the terraform executable prior to fetching a JWT-SVID, preventing credential issuance when terraform is absent from PATH.
func PrepareTerraform(ctx context.Context, cfg Config, layerDir string, args, environ []string) (Invocation, error) {
	terraform, err := exec.LookPath("terraform")
	if err != nil {
		return Invocation{}, fmt.Errorf("operatorops: %w", err)
	}
	inv := Invocation{
		Path: terraform,
		Args: append([]string{"terraform"}, args...),
		Env:  removeJWTEnv(environ),
	}

	subject, found, err := ReadOperatorSubject(layerDir)
	if err != nil {
		return Invocation{}, err
	}
	if !found {
		return inv, nil
	}
	inv.Subject = subject
	inv.HasSubject = true
	jwt, err := FetchJWT(ctx, ResolveWrapperPath(cfg, subject), "-spiffeID", FormatOperatorSPIFFEPath(cfg.OwnerCode, subject))
	if err != nil {
		return Invocation{}, err
	}
	inv.Env = BuildTerraformEnv(environ, jwt)
	return inv, nil
}
