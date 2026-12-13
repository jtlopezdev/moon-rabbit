import Testing

@testable import MoonRabbit

struct ShellEnvironmentTests {
    @Test
    func launchEntriesCanOverrideAnInheritedValue() {
        let entries = ShellEnvironment.entries(
            inheriting: ["HOME": "/account", "LANG": "C"],
            overriding: ["HOME": "/fixture", "ZDOTDIR": "/bundle/zsh"])
        #expect(entries.contains("HOME=/fixture") && !entries.contains("HOME=/account"))
        #expect(entries.contains("ZDOTDIR=/bundle/zsh") && entries.contains("LANG=C"))
    }

    @Test
    func inheritsAccountAgentAndLocaleValues() {
        let parent = [
            "DISPLAY": ":0", "HOME": "/home/test", "LANG": "fr_FR.UTF-8",
            "LC_ALL": "C", "LC_CTYPE": "fr_FR.UTF-8", "LC_NUMERIC": "de_DE.UTF-8",
            "LOGNAME": "login", "SSH_AUTH_SOCK": "/tmp/agent=a b", "USER": "user",
            "TERM": "parent", "COLORTERM": "parent", "SHELL": "/bin/bash", "UNRELATED": "ignored",
        ]
        #expect(
            ShellEnvironment.entries(inheriting: parent) == [
                "COLORTERM=truecolor", "DISPLAY=:0", "HOME=/home/test", "LANG=fr_FR.UTF-8",
                "LC_ALL=C", "LC_CTYPE=fr_FR.UTF-8", "LC_NUMERIC=de_DE.UTF-8", "LOGNAME=login",
                "SSH_AUTH_SOCK=/tmp/agent=a b", "TERM=xterm-256color", "USER=user",
            ])
    }

    @Test(arguments: [nil, ""] as [String?])
    func usesUTF8FallbackForAnUnspecifiedLanguage(language: String?) {
        var parent = [String: String]()
        parent["LANG"] = language
        #expect(
            ShellEnvironment.entries(inheriting: parent) == [
                "COLORTERM=truecolor", "LANG=en_US.UTF-8", "TERM=xterm-256color",
            ])
    }
}
