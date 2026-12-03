import Testing

@testable import MoonRabbit

struct ShellEnvironmentTests {
    @Test
    func inheritsAccountAgentAndLocaleValues() {
        let parent = [
            "DISPLAY": ":0", "HOME": "/home/test", "LANG": "fr_FR.UTF-8",
            "LC_ALL": "C", "LC_CTYPE": "fr_FR.UTF-8", "LC_NUMERIC": "de_DE.UTF-8",
            "LOGNAME": "login", "SSH_AUTH_SOCK": "/tmp/agent=a b", "USER": "user",
            "TERM": "parent", "COLORTERM": "parent", "UNRELATED": "ignored",
        ]
        #expect(
            ShellEnvironment.entries(inheriting: parent, terminalName: "fixture") == [
                "COLORTERM=truecolor", "DISPLAY=:0", "HOME=/home/test", "LANG=fr_FR.UTF-8",
                "LC_ALL=C", "LC_CTYPE=fr_FR.UTF-8", "LC_NUMERIC=de_DE.UTF-8", "LOGNAME=login",
                "SSH_AUTH_SOCK=/tmp/agent=a b", "TERM=fixture", "USER=user",
            ])
    }

    @Test(arguments: [nil, ""] as [String?])
    func usesUTF8FallbackForAnUnspecifiedLanguage(language: String?) {
        var parent = [String: String]()
        parent["LANG"] = language
        #expect(
            ShellEnvironment.entries(inheriting: parent, terminalName: "fixture") == [
                "COLORTERM=truecolor", "LANG=en_US.UTF-8", "TERM=fixture",
            ])
    }
}
