# Upgrading a HAL Implementation

Your HAL service implements one version of a component's interface, and you need
it to implement a later one. `scripts/upgrade_diff.sh` shows what changed in the
contract between the two.

Every released version stays in the repository, so check out the latest release
and run the script with your version and the one you are moving to. You can go
straight to the target, without stepping through the versions in between.

```bash
./scripts/upgrade_diff.sh audiomixer                    # list the released versions
./scripts/upgrade_diff.sh audiomixer 0.3.0.0 0.4.1.0    # compare two of them
```

or, with xts (`xts alias add halif.xts` registers the commands):

```bash
xts halif interface upgrade audiomixer 0.3.0.0 0.4.1.0
```

It prints the interface changes and writes three files to
`out/upgrade/audiomixer-0.3.0.0-to-0.4.1.0/`:

| File | What it is | How to use it |
| --- | --- | --- |
| `interface-changes.txt` | Every type, method, field and enum value added, removed or changed | Your checklist: work through it line by line |
| `contract.diff` | The full diff of the AIDL, hand-written headers, documentation, HAL Feature Profile and imported versions | Read it for the behaviour behind each change |
| `prompt.md` | A prompt for an AI agent | Add the path to your code and give it to the agent |

The first line of `interface-changes.txt` tells you the size of the job:

- `breaking`: existing code has to change.
- `major`: additions only.
- `none`: the interface is the same. Check `contract.diff` for changed behaviour.

## Making the changes

Link your service to the new version ([Build Integration](build_integration.md)),
then work through the checklist, or give `prompt.md` to an AI agent. The prompt
makes the agent list every change against your code for you to agree before it
edits anything.

A clean build is not enough. The compiler finds new, changed and removed methods
in the interfaces you implement, but not:

- a new field in a parcelable you fill in, which is sent with its default value
- a new listener method, which your service never calls
- a new enum value
- a behaviour change described only in comments or documentation

When every line of the checklist is dealt with, run the vendor test suite for the
new version.
