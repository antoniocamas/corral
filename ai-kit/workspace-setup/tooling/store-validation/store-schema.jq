# store-schema.jq — what a valid workspace-setup store looks like, as a program.
#
# Input: a parsed manifest.json. Output: one tab-separated line per finding or expectation,
# read by validate-store.sh beside it. Two kinds of line, because a schema can settle the
# shape on its own but not whether what the shape names exists:
#
#   V <message>                 a shape violation, already phrased for the reporter
#   L <level-or-dot>            the stored level, which must resolve to a directory
#   D <path-or-dot>             a stored path, which must resolve to a directory
#   F <file> <message>          a file the store must carry, and what to say if it does not
#   S <slug>                    a slug the manifest accounts for
#   I <workspace_type_id>       this shape's identifier, for the one-home rule
#
# The workspace root is carried as "." on every L and D line, never as an empty field: bash's
# `read` with a single-character IFS collapses two adjacent tabs into one and silently shifts
# every field after it.
#
# The slug rule is stated here because the script may not reach outside its own directory to
# borrow the tooling's — see validate-store.sh's header. It must stay identical to the
# tooling's own slugify, since a slug derived two ways names a file that exists for one side
# only.

def slug:
  if (. == null) or (. == "") or (. == ".") then "root"
  else (gsub("^/+"; "") | gsub("/+$"; "") | gsub("/"; "-") | ascii_downcase)
  end;

def viol(message): "V\t" + message;

def entry_findings($e; $where; $verdicts):
  if ($e | type) != "object" then
    viol($where + " is a " + ($e | type) + ", not an object")
  else
    (if ($e | has("path") | not) then viol($where + " carries no 'path'")
     elif ($e.path | type) != "string" then
       viol($where + " has a non-string 'path': " + ($e.path | tojson))
     else empty end),
    (if ($e | has("has_accepted_proposal") | not) then
       viol($where + " carries no 'has_accepted_proposal'")
     elif ($e.has_accepted_proposal | type) != "boolean" then
       viol($where + " has a non-boolean 'has_accepted_proposal': "
            + ($e.has_accepted_proposal | tojson))
     else empty end),
    (if ($e | has("verdict") | not) then viol($where + " carries no 'verdict'")
     elif ($verdicts | index($e.verdict)) == null then
       viol($where + " has verdict " + ($e.verdict | tojson) + ", not one of "
            + ($verdicts | join(", ")))
     else empty end)
  end;

def recon_findings($key; $entry; $routings; $behaviorals):
  if ($entry | type) != "object" then
    viol("reconciliations." + $key + " is a " + ($entry | type) + ", not an object")
  else
    (if ($entry | has("routing") | not) then
       viol("reconciliations." + $key + " carries no 'routing'")
     elif ($routings | index($entry.routing)) == null then
       viol("reconciliations." + $key + ".routing is " + ($entry.routing | tojson)
            + ", not one of " + ($routings | join(", ")))
     else empty end),
    (if ($entry | has("behavioral") | not) then
       viol("reconciliations." + $key + " carries no 'behavioral'")
     elif ($behaviorals | index($entry.behavioral)) == null then
       viol("reconciliations." + $key + ".behavioral is " + ($entry.behavioral | tojson)
            + ", not one of " + ($behaviorals | join(", ")))
     else empty end)
  end;

if (type != "object") then
  viol("the manifest is a " + (type) + ", not a JSON object")
else
  . as $m
  | ["A", "B", "D", "E1", "E2"] as $groups
  | ["compliant", "compliant-setup-not-run", "non-contract"] as $verdicts
  | ["shared", "reconciled", "none"] as $routings
  | ["shared", "reconciled", "scoped", "none"] as $behaviorals
  | (if (($m.repositories_or_subprojects | type) == "array")
     then $m.repositories_or_subprojects else [] end) as $entries
  | (if (($m.reconciliations | type) == "object") then $m.reconciliations else {} end) as $recon
  | (
  # ---- shape: the keys the contract requires, and the ones it retired -------------------
  (["workspace_type_id", "group", "level", "repositories_or_subprojects"][] as $k
    | select($m | has($k) | not)
    | viol("missing required key '" + $k + "'")),
  (["placement", "mechanisms"][] as $k
    | select($m | has($k))
    | viol("carries the retired key '" + $k
           + "' — no mechanism is stored: it follows from the group, and the level is stored once")),

  # ---- shape: types and enums ----------------------------------------------------------
  (select(($m | has("workspace_type_id")) and (($m.workspace_type_id | type) != "string"))
    | viol("workspace_type_id is a " + ($m.workspace_type_id | type) + ", not a string")),
  (select(($m | has("level")) and (($m.level | type) != "string"))
    | viol("level is a " + ($m.level | type) + ", not a string")),
  (select(($m | has("group")) and (($groups | index($m.group)) == null))
    | viol("group " + ($m.group | tojson) + " is not one of " + ($groups | join(", ")))),
  (select(($m | has("repositories_or_subprojects"))
          and (($m.repositories_or_subprojects | type) != "array"))
    | viol("repositories_or_subprojects is a " + ($m.repositories_or_subprojects | type)
           + ", not an array")),
  (select((($m.repositories_or_subprojects | type) == "array")
          and (($m.repositories_or_subprojects | length) == 0))
    | viol("repositories_or_subprojects is empty — a store names at least one repository or subproject")),
  (select(($m | has("reconciliations")) and (($m.reconciliations | type) != "object"))
    | viol("reconciliations is a " + ($m.reconciliations | type) + ", not an object")),

  # ---- shape: each entry, each reconciliation ------------------------------------------
  ($entries | to_entries[]
    | entry_findings(.value; "repositories_or_subprojects[" + (.key | tostring) + "]"; $verdicts)),
  ($recon | to_entries[] | recon_findings(.key; .value; $routings; $behaviorals)),

  # ---- what the store names, which must exist ------------------------------------------
  (select(($m.level | type) == "string")
    | "L\t" + (if $m.level == "" then "." else $m.level end)),
  ($entries[] | select((type == "object") and ((.path | type) == "string"))
    | "D\t" + (if .path == "" then "." else .path end)),
  ($entries[] | select((type == "object") and ((.path | type) == "string"))
    | select(.has_accepted_proposal == true)
    | (.path | slug) as $s
    | "F\tproposals/" + $s + ".md\t'" + (if .path == "" then "." else .path end)
      + "' is flagged has_accepted_proposal=true but proposals/" + $s + ".md is missing"),
  ($recon | to_entries[] | select((.value | type) == "object") | . as $r
    | (select($r.value.routing == "reconciled")
       | "F\treconciliations/" + $r.key + "-routing.md\treconciliations." + $r.key
         + ".routing is 'reconciled' but reconciliations/" + $r.key + "-routing.md is missing"),
      (select($r.value.behavioral == "reconciled")
       | "F\treconciliations/" + $r.key + "-behavioral.md\treconciliations." + $r.key
         + ".behavioral is 'reconciled' but reconciliations/" + $r.key
         + "-behavioral.md is missing")),
  ($entries[] | select((type == "object") and ((.path | type) == "string"))
    | "S\t" + (.path | slug)),
  (select(($m.workspace_type_id | type) == "string") | "I\t" + $m.workspace_type_id)
  )
end
