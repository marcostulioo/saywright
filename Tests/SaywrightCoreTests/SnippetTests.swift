import Testing
@testable import SaywrightCore

struct SnippetTests {
    @Test func eachNameInBracketsStartsASnippet() {
        let text = """
        Anything above the first name explains the file.

        [my signature, signature]
        Best regards,

          Marcos

        [review]
        # Review
        - [ ] see [the guide](https://example.com)
        [1] a note
        """
        #expect(parseSnippets(text) == [
            Snippet(names: ["my signature", "signature"], text: "Best regards,\n\n  Marcos"),
            Snippet(names: ["review"], text: "# Review\n- [ ] see [the guide](https://example.com)\n[1] a note"),
        ])
    }

    @Test func aNameWithoutATextIsNotASnippet() {
        #expect(parseSnippets("[empty]\n\n[ , ]\ntext\n[link]\nhttps://example.com") == [Snippet(names: ["link"], text: "https://example.com")])
    }

    @Test func windowsLineBreaksAreRead() {
        #expect(parseSnippets("[link]\r\none\r\ntwo\r\n") == [Snippet(names: ["link"], text: "one\ntwo")])
    }

    let vocabulary = Vocabulary(snippets: [
        Snippet(names: ["minha assinatura", "assinatura"], text: "Marcos"),
        Snippet(names: ["Revisão"], text: "Revise"),
        Snippet(names: ["revisao"], text: "never reached"),
        Snippet(names: ["meu email", "pull request"], text: "me@example.com"),
    ])

    @Test(arguments: [
        ("minha assinatura", "Marcos"),
        ("Assinatura.", "Marcos"),
        ("  Minha,  assinatura!\n", "Marcos"),
        ("revisao", "Revise"),
        ("REVISÃO", "Revise"),
        ("Meu e-mail.", "me@example.com"),
        ("pullrequest", "me@example.com"),
        ("coloca a minha assinatura", nil),
        ("assinaturas", nil),
        ("...", nil),
        ("", nil),
    ])
    func aSnippetIsFoundWhenItsNameIsAllThatWasSaid(said: String, expected: String?) {
        #expect(vocabulary.snippet(named: said)?.text == expected)
    }
}
