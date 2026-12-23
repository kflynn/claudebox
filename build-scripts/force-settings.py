import json
import os
import shutil
import sys
from pathlib import Path

def config_path(which, env_override=None):
    config_dir = Path.home()

    if env_override is not None:
        override_dir = os.environ.get(env_override)

        if override_dir:
            config_dir = override_dir

    path_root = Path(config_dir).expanduser()

    print(f"config_path {which} -> {path_root / which}")

    return path_root / which


class Config:
    def __init__(self, which, env_override=None):
        self.path = config_path(which, env_override)

        self.config = (
            json.loads(self.path.read_text())
            if self.path.exists()
            else {}
        )

    def save(self):
        self.path.parent.mkdir(parents=True, exist_ok=True)

        if self.path.exists():
            shutil.copy2(self.path, self.path.with_name(self.path.name + ".bak"))

        self.path.write_text(json.dumps(self.config, indent=2) + "\n")


project = "/work"


def force_claude():
    ClaudeConfig = Config(".claude.json", env_override="CLAUDE_CONFIG_DIR")

    ClaudeConfig.config["hasCompletedOnboarding"] = True
    ClaudeConfig.config["hasSeenAutoDefaultNudge"] = True
    ClaudeConfig.config.setdefault("theme", "auto")
    ClaudeConfig.config.setdefault("projects", {}).setdefault(project, {})[
        "hasTrustDialogAccepted"
    ] = True

    ClaudeSettings = Config(".claude/settings.json", env_override="CLAUDE_CONFIG_DIR")

    ClaudeSettings.config["skipDangerousModePermissionPrompt"] = True

    permissions = ClaudeSettings.config.setdefault("permissions", {})
    permissions["defaultMode"] = "bypassPermissions"

    ClaudeSettings.save()
    ClaudeConfig.save()


def force_copilot():
    CopilotConfig = Config(".copilot/config.json")

    trusted_folders = CopilotConfig.config.setdefault("trustedFolders", [])

    if project not in trusted_folders:
        trusted_folders.append(project)

    CopilotSettings = Config(".copilot/settings.json")

    CopilotSettings.config["defaultPermissionMode"] = "allow-all"

    CopilotSettings.save()
    CopilotConfig.save()


# Which agent's settings to force: "claude", "copilot", or "all". Per-agent
# image variants pass their own agent so an image only carries (and trusts)
# the agent it actually contains.
which = sys.argv[1] if len(sys.argv) > 1 else "all"

if which not in ("claude", "copilot", "all"):
    sys.exit(
        f"force-settings.py: unknown agent {which!r} "
        "(expected claude, copilot, or all)"
    )

if which in ("claude", "all"):
    force_claude()

if which in ("copilot", "all"):
    force_copilot()
