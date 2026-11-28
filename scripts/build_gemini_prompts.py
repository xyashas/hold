"""Assembles docs/gemini/task-*.md from the templates and the current contract/stub files.
Run again whenever a contract file changes:  python scripts/build_gemini_prompts.py"""
from pathlib import Path

root = Path(__file__).resolve().parent.parent
g = root / "docs" / "gemini"
read = lambda p: (root / p).read_text(encoding="utf-8").rstrip()

subs = {
    "MODELS": read("Hold/Core/Models.swift"),
    "SETTINGS": read("Hold/Core/AppSettings.swift"),
    "THEME": read("Hold/Core/Theme.swift"),
    "STORE": read("Hold/Features/Clipboard/ClipboardStore.swift"),
    "MONITOR": read("Hold/Features/Clipboard/ClipboardMonitor.swift"),
    "WINDOWS": read("Hold/Features/Windows/WindowService.swift"),
    "FUZZY": read("Hold/Features/Search/FuzzyMatch.swift"),
    "PERMS": read("Hold/Permissions/Permissions.swift"),
    "ONBOARD": read("Hold/Onboarding/OnboardingView.swift"),
    "SETTINGSVIEW": read("Hold/Settings/SettingsView.swift"),
}
pre = (g / "_preamble.md").read_text(encoding="utf-8")
tasks = {
    "task-1-clipboard-engine.md": ("_task1.md", "clipboard-engine"),
    "task-2-window-switcher.md": ("_task2.md", "window-switcher"),
    "task-3-search-onboarding-settings.md": ("_task3.md", "search-onboarding-settings"),
}
for out, (tpl, branch) in tasks.items():
    text = pre.replace("{{BRANCH}}", branch) + (g / tpl).read_text(encoding="utf-8")
    for k, v in subs.items():
        text = text.replace("{{" + k + "}}", v)
    (g / out).write_text(text, encoding="utf-8")
    print(out, len(text), "chars")
