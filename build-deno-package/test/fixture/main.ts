import dependency from "to-regex-range";

const values = {
	library: /* nix-library: fixture */ 'fixture',
	binary: /* nix-binary: fixture-utils */ "fixture-tool",
	unmarked: "fixture",
	inString: "/* nix-library: absent */ 'absent'",
	plain: /* nix-binary: absent-utils */ "plain-tool",
	dependency: dependency.library,
	transitive: dependency.transitive,
};

console.log(JSON.stringify(values));
