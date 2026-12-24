# Upgrading a HAL Implementation

Your HAL service implements one version of a component's interface, for example
`audiomixer/0.3.0.0`, and you need it to implement a later one, for example
`audiomixer/0.4.1.0`. The difference between those two directories is the
difference in the contract, and it is the input to the upgrade, whether you make
the changes yourself or give them to an AI agent.

Every released version stays in the repository, so a checkout of the latest
release tag contains both. Compare your version directly with the target. There
is no need to step through the versions in between.

## 1. Choose the versions

From the root of the repository, at the latest release tag:

```bash
ls audiomixer                               # every released version
grep audiomixer: versions_released.yaml     # the version in this release
```

Set the versions used by the rest of this page:

```bash
COMPONENT=audiomixer
OLD=0.3.0.0                     # the version your code implements
NEW=0.4.1.0                     # the version you are moving to
OUT=../upgrade-$COMPONENT       # where the diffs are written
mkdir -p "$OUT"
```

## 2. Generate the diffs

| File | What it tells you | How to use it |
| --- | --- | --- |
| `interface-changes.txt` | Each type, method, field and enum value added, removed or changed | The checklist: every line is either a code change or a decision that none is needed |
| `aidl.diff` | The full AIDL difference, including comments | The required behaviour of each method: errors, states and ordering |
| `docs.diff` | Changes to the component's specification | Behaviour that changed without a signature change |
| `hfp.diff` | Changes to the HAL Feature Profile | New or changed capabilities to declare for your platform |
| `dependencies.diff` | Changes to the versions of the interfaces it imports | The other interfaces your build must move to |

### Interface changes

A plain diff of the AIDL also shows formatting and comment changes. The
structural comparison in
[linux_binder_idl](https://github.com/rdkcentral/linux_binder_idl) lists only
changes to the interface itself. It needs Python 3 and no build:

```bash
git clone --depth 1 --branch "$(grep -v '^#' binder_sdk.version)" \
    https://github.com/rdkcentral/linux_binder_idl ../linux_binder_idl
AIDL_OPS=../linux_binder_idl/host/aidl_ops.py

python3 "$AIDL_OPS" dump-surface "$COMPONENT/$OLD" --out "$OUT/old.surface"
python3 "$AIDL_OPS" dump-surface "$COMPONENT/$NEW" --out "$OUT/new.surface"
python3 "$AIDL_OPS" diff-surface "$OUT/old.surface" "$OUT/new.surface" \
    > "$OUT/interface-changes.txt"
```

For `audiomixer` from `0.3.0.0` to `0.4.1.0`, the two directories differ in more
than 100 files, and the structural comparison lists 12 changes. Three of them:

```text
class: breaking
  method_added  interface com.rdk.hal.audiomixer.IAudioOutputPort  @nullable ActiveOutputFormat getActiveOutputFormat()
  field_changed  parcelable com.rdk.hal.audiomixer.MixerInput  name  [old: @nullable String name]  [new: @nullable @utf8InCpp String name]
  field_added  parcelable com.rdk.hal.audiomixer.OutputPortCapabilities  boolean supportsDolbyAtmos
```

The first line is the class of the whole upgrade:

- `breaking`: existing methods, fields or types changed or were removed, so
  existing code has to change.
- `major`: additions only.
- `none`: the interface is identical. Check `docs.diff` for changed behaviour.

### Behaviour, capabilities and dependencies

```bash
git diff --no-index "$COMPONENT/$OLD/com"  "$COMPONENT/$NEW/com"  > "$OUT/aidl.diff"
git diff --no-index "$COMPONENT/$OLD/docs" "$COMPONENT/$NEW/docs" > "$OUT/docs.diff"
git diff --no-index "$COMPONENT/$OLD/interface.yaml" \
    "$COMPONENT/$NEW/interface.yaml" > "$OUT/dependencies.diff"

# Components with a HAL Feature Profile
git diff --no-index "$COMPONENT/$OLD/hfp-$COMPONENT.yaml" \
    "$COMPONENT/$NEW/hfp-$COMPONENT.yaml" > "$OUT/hfp.diff"
```

`git diff --no-index` exits with status 1 when it finds differences. The
`include/` and `src/` directories hold C++ generated from the AIDL, so they are
left out.

## 3. Upgrade the code

1. Build against the new version by changing the version your service links to,
   as described in [Build Integration](build_integration.md), together with the
   versions in `dependencies.diff`.
2. Work through `interface-changes.txt` one line at a time, reading the matching
   part of `aidl.diff` for the required behaviour.
3. Read `docs.diff` for behaviour that changed without a signature change.
4. Update your platform's HAL Feature Profile from `hfp.diff`, and return the
   same values from `getCapabilities()`.

The compiler finds only part of the work:

| Change | Found by the compiler? |
| --- | --- |
| Method added to an interface you implement | Yes: the class stays abstract until you implement it |
| Method, field or type changed or removed | Yes, wherever your code uses it |
| Field added to a parcelable you fill in | **No**: it is sent with its default value |
| Method added to a listener you call | **No**: the event is never sent |
| Enum value added | **No**, unless your build treats an unhandled `switch` case as an error |
| Behaviour changed in comments or documentation | **No** |

## 4. Upgrade with an AI agent

Give the agent access to your source code, this repository and the generated
diffs, then use a prompt such as this one, with your own versions and paths:

```text
Upgrade my HAL service from audiomixer 0.3.0.0 to audiomixer 0.4.1.0.

My implementation:        <path to your source>
Old contract:             <rdk-halif-aidl>/audiomixer/0.3.0.0
New contract:             <rdk-halif-aidl>/audiomixer/0.4.1.0
Contract differences:     <path>/upgrade-audiomixer

Start with interface-changes.txt: it lists every interface change. Use
aidl.diff and docs.diff for the required behaviour, hfp.diff for capabilities,
and dependencies.diff for the imported versions. The new contract directory is
the authority if anything is unclear.

1. Before changing any code, give me a table with one row per line of
   interface-changes.txt, plus one row for each behaviour change you find in
   aidl.diff and docs.diff. For each row, name the file and function in my code
   that it affects and the change needed, or say why none is needed.
2. List anything that needs a decision from me or information about the
   hardware. Don't invent hardware behaviour or return placeholder values.
3. When I have agreed the table, make the changes, build against 0.4.1.0, and
   report the result for each row.

Don't change anything that the contract differences don't require.
```

Review the table before the code. A line of `interface-changes.txt` with no row
is a change that has been missed.

## 5. Check the result

- Every line of `interface-changes.txt` has a code change or a reason why none is
  needed.
- The service builds against the new version, with nothing still linked to the
  old one.
- `getInterfaceVersion()` reports the new version, encoded as described in the
  [AIDL Versioning Guide](versioning-guide.md#version-encoding).
- The vendor test suite for the new version passes on the target.
