import { parseSync } from "@babel/core";
import { walk } from "@std/fs/walk";

type Kind = "library" | "binary";
type Lookup = {
	packages: Record<string, string | null>;
	prefix: string;
	suffix: string;
};
type Token = {
	type: string | { label: string };
	value: unknown;
	start: number;
	end: number;
	loc: { start: { line: number } };
};

const [configText, referencesPath, buildTop] = Deno.args;
const config: Record<Kind, Lookup> = JSON.parse(configText);

const source = await Deno.realPath(".");
const writable = `${await Deno.realPath(buildTop)}/`;

const errors: string[] = [];
const references = new Set<string>();

const isFile = (path: string) =>
	Deno.stat(path).then((s) => s.isFile, () => false);

function tokenize(file: string, text: string): Token[] {
	const plugins: ("typescript" | "jsx" | "decorators")[] = ["decorators"];
	if (/\.[cm]?tsx?$/.test(file)) plugins.push("typescript");
	if (!/\.[cm]?ts$/.test(file)) plugins.push("jsx");
	const ast = parseSync(text, {
		filename: file,
		configFile: false,
		babelrc: false,
		sourceType: "unambiguous",
		parserOpts: {
			tokens: true,
			errorRecovery: true,
			allowReturnOutsideFunction: true,
			plugins,
		},
	});
	return (ast as unknown as { tokens: Token[] }).tokens;
}

async function replaceIn(file: string) {
	const shown = file.startsWith(`${source}/`)
		? file.slice(source.length + 1)
		: file;
	const text = await Deno.readTextFile(file);
	if (!/\/\*\s*nix-(?:library|binary)\b/.test(text)) return;

	let output = "";
	let copied = 0;
	const tokens = tokenize(file, text);
	for (const [i, token] of tokens.entries()) {
		if (token.type !== "CommentBlock") continue;
		const marker = /^\s*nix-(library|binary)\s*(?::\s*(.*?)\s*)?$/s.exec(
			String(token.value),
		);
		if (!marker) continue;
		const [, kind, attribute = ""] = marker;
		const fail = (message: string) =>
			errors.push(
				`${shown}:${token.loc.start.line}: /*${token.value}*/ ${message}`,
			);
		if (!/^\S+$/.test(attribute)) {
			fail("does not name an attribute of nixPackages");
			continue;
		}
		const literal = tokens[i + 1];
		if (typeof literal.type === "string" || literal.type.label !== "string") {
			fail("is not directly before a plain string literal");
			continue;
		}
		const { packages, prefix, suffix } = config[kind as Kind];
		if (!Object.hasOwn(packages, attribute)) {
			fail(
				`names an attribute missing from nixPackages, add ${attribute}; it has: ${
					Object.keys(packages).join(", ") || "nothing"
				}`,
			);
			continue;
		}
		const root = packages[attribute];
		if (root === null) continue;
		const name = String(literal.value);
		if (!/^[^\s/]+$/.test(name)) {
			fail(`is before ${JSON.stringify(name)}, which is not a bare name`);
			continue;
		}
		const path = `${root}/${prefix}${name}${suffix}`;
		if (!(await isFile(path))) {
			fail(`needs ${prefix}${name}${suffix}, which is not in ${root}`);
			continue;
		}
		if (!file.startsWith(writable)) {
			fail("is outside of the build directory and cannot be replaced");
			continue;
		}
		references.add(path);
		output += text.slice(copied, literal.start) + JSON.stringify(path);
		copied = literal.end;
	}
	if (copied === 0) return;

	const temporary = `${file}.nix-markers`;
	const { mode } = await Deno.stat(file);
	await Deno.writeTextFile(temporary, output + text.slice(copied));
	if (mode !== null) await Deno.chmod(temporary, mode);
	await Deno.rename(temporary, file);
}

const isScript = (path: string) =>
	/\.[cm]?[jt]sx?$/.test(path) && !/\.d\.[cm]?ts$/.test(path);

async function resolveLink(path: string) {
	try {
		const target = await Deno.realPath(path);
		return { target, ...await Deno.stat(target) };
	} catch (error) {
		if (error instanceof Deno.errors.NotFound) return undefined;
		throw error;
	}
}

const files = new Set<string>();
const walked = new Set<string>();
const queue = [source];
for (const root of queue) {
	if ([...walked].some((dir) => `${root}/`.startsWith(`${dir}/`))) continue;
	walked.add(root);
	for await (const entry of walk(root, { includeDirs: false })) {
		if (!entry.isSymlink) {
			if (isScript(entry.path)) files.add(entry.path);
			continue;
		}
		const link = await resolveLink(entry.path);
		if (link?.isFile && isScript(link.target)) files.add(link.target);
		if (link?.isDirectory) {
			const modules = `${link.target}/`.lastIndexOf("/node_modules/");
			queue.push(
				modules === -1
					? link.target
					: link.target.slice(0, modules + "/node_modules".length),
			);
		}
	}
}
for (const file of files) await replaceIn(file);

if (errors.length > 0) {
	for (const error of errors) console.error(`ERROR: ${error}`);
	Deno.exit(1);
}
await Deno.writeTextFile(
	referencesPath,
	[...references].sort().map((path) => `${path}\n`).join(""),
);
