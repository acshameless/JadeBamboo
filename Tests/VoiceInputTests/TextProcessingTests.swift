import Foundation
import XCTest
@testable import VoiceInputCore

final class TextProcessingTests: XCTestCase {
    override func tearDown() {
        MockURLProtocol.handler = nil
        super.tearDown()
    }

    // MARK: SmartPunctuator (5 Languages + Embedded Clauses + Multi-Connector)

    func testSmartPunctuatorChineseJapaneseKoreanEnglishFrench() {
        // Chinese
        XCTAssertEqual(SmartPunctuator.punctuate("今天天气怎么样"), "今天天气怎么样？")
        XCTAssertEqual(SmartPunctuator.punctuate("这个功能可以吗"), "这个功能可以吗？")
        XCTAssertEqual(SmartPunctuator.punctuate("这个设计太棒了"), "这个设计太棒了！")
        XCTAssertEqual(SmartPunctuator.punctuate("我已经完成了全部重构工作"), "我已经完成了全部重构工作。")
        // Embedded interrogative in declarative clause must NOT get '?'
        XCTAssertEqual(SmartPunctuator.punctuate("我不知道为什么会这样"), "我不知道为什么会这样。")
        // Multi-connector Chinese sentence inserts commas before ALL non-overlapping connectors
        let multi = SmartPunctuator.punctuate("因为时间紧张所以我们先发版但是明天继续优化")
        XCTAssertTrue(multi.contains("，所以"))
        XCTAssertTrue(multi.contains("，但是"))
        XCTAssertTrue(multi.hasSuffix("。"))

        // Japanese
        XCTAssertEqual(SmartPunctuator.punctuate("今日はいい天気ですか"), "今日はいい天気ですか？")
        XCTAssertEqual(SmartPunctuator.punctuate("音声入力はとても便利です"), "音声入力はとても便利です。")

        // Korean
        XCTAssertEqual(SmartPunctuator.punctuate("오늘 날씨가 어때요"), "오늘 날씨가 어때요?")
        XCTAssertEqual(SmartPunctuator.punctuate("이 기능은 정말 편리합니다"), "이 기능은 정말 편리합니다.")

        // English: real question vs exclamative/imperative declarative
        XCTAssertEqual(SmartPunctuator.punctuate("what time is it"), "what time is it?")
        XCTAssertEqual(SmartPunctuator.punctuate("hello world"), "hello world.")
        XCTAssertEqual(SmartPunctuator.punctuate("what a wonderful morning"), "what a wonderful morning.")

        // French
        XCTAssertEqual(SmartPunctuator.punctuate("est-ce que tu viens demain"), "est-ce que tu viens demain?")
        XCTAssertEqual(SmartPunctuator.punctuate("bonjour tout le monde"), "bonjour tout le monde.")
    }

    // MARK: UnitNormalizer (Zero, Bare 100, Radio 5G, CLI Protection)

    func testUnitNormalizerEngineeringUnitsAndLiteralProtection() {
        XCTAssertEqual(UnitNormalizer.normalize("主频一百兆赫兹"), "主频100 MHz")
        XCTAssertEqual(UnitNormalizer.normalize("主频一百零五兆赫兹"), "主频105 MHz")
        XCTAssertEqual(UnitNormalizer.normalize("缓存一千零二十四兆字节"), "缓存1024 MB")
        XCTAssertEqual(UnitNormalizer.normalize("延迟十到二十毫秒"), "延迟10–20 ms")
        XCTAssertEqual(UnitNormalizer.normalize("需要两个G内存"), "需要2 GB内存")
        XCTAssertEqual(UnitNormalizer.normalize("升级到三点五版本"), "升级到3.5 版本")
        XCTAssertEqual(UnitNormalizer.normalize("准确率百分之九十九点五"), "准确率99.5%")
        XCTAssertEqual(UnitNormalizer.normalize("完成度百分之百"), "完成度100%")

        // Radio 5G / 5G-A must NEVER be converted to 5 GB, while "8G RAM" / "A方案配8G内存" works
        XCTAssertEqual(UnitNormalizer.normalize("测试5G基站和5G-A网络"), "测试5G基站和5G-A网络")
        XCTAssertEqual(UnitNormalizer.normalize("A方案配8G内存"), "A方案配8 GB内存")

        // CLI commands (including dotnet/uv/node/go), URLs, and quoted literals are strictly protected
        let cli = "执行 git commit -m \"一百兆赫兹\" 然后看 https://example.com/100"
        XCTAssertEqual(UnitNormalizer.normalize(cli), cli)
        let dotnetCmd = "运行 dotnet build 一百兆赫兹"
        XCTAssertEqual(UnitNormalizer.normalize(dotnetCmd), dotnetCmd)
    }

    // MARK: TranscriptStateManager

    func testTranscriptStateManagerLocalAgreementShrinkageRebaseAndSessionIsolation() {
        let mgr = TranscriptStateManager()
        mgr.startSession(42)

        let s1 = mgr.acceptPartial(sessionId: 42, hypothesis: "今天下午三点")
        XCTAssertEqual(s1?.stablePrefix, "")
        XCTAssertEqual(s1?.partialTail, "今天下午三点")

        let s2 = mgr.acceptPartial(sessionId: 42, hypothesis: "今天下午三点开会")
        XCTAssertEqual(s2?.stablePrefix, "今天下午三点")
        XCTAssertEqual(s2?.partialTail, "开会")

        // Explicit stable prefix shrinkage rebase preserves invariant: stablePrefix + partialTail == displayText
        let s3 = mgr.acceptPartial(sessionId: 42, hypothesis: "今天下午两点", explicitStablePrefix: "今天下午")
        XCTAssertNotNil(s3)
        XCTAssertEqual((s3?.stablePrefix ?? "") + (s3?.partialTail ?? ""), s3?.displayText)

        // Stale session ID is strictly rejected
        XCTAssertNil(mgr.acceptPartial(sessionId: 41, hypothesis: "旧会话污染"))

        // Final commit seals transcript
        let fin = mgr.commitFinal(sessionId: 42, text: "今天下午两点开会。")
        XCTAssertEqual(fin?.finalText, "今天下午两点开会。")
        XCTAssertNil(mgr.acceptPartial(sessionId: 42, hypothesis: "晚到的partial"))
    }

    // MARK: LLMRefiner (Security, Prompt Delimiters, Conservation Invariants, HTTP Contract)

    func testLLMEndpointURLAndRedirectPolicy() {
        XCTAssertEqual(
            LLMRefiner.buildEndpointURL(baseURL: "https://api.openai.com/v1")?.absoluteString,
            "https://api.openai.com/v1/chat/completions"
        )
        XCTAssertEqual(
            LLMRefiner.buildEndpointURL(baseURL: "http://localhost:11434/v1")?.absoluteString,
            "http://localhost:11434/v1/chat/completions"
        )
        XCTAssertThrowsError(try LLMRefiner.validatedEndpointURL(baseURL: "http://example.com/v1")) { error in
            XCTAssertEqual(error as? LLMRefinerError, .insecureBaseURL)
        }

        let origHTTPS = URL(string: "https://api.openai.com/v1/chat/completions")!
        let sameOriginHTTPS = URL(string: "https://api.openai.com/v2/chat/completions")!
        let downgradeHTTP = URL(string: "http://api.openai.com/v1/chat/completions")!
        let crossOriginHTTPS = URL(string: "https://evil.example.com/v1/chat/completions")!

        XCTAssertTrue(LLMRefiner.isRedirectAllowed(from: origHTTPS, to: sameOriginHTTPS))
        XCTAssertFalse(LLMRefiner.isRedirectAllowed(from: origHTTPS, to: downgradeHTTP))
        XCTAssertFalse(LLMRefiner.isRedirectAllowed(from: origHTTPS, to: crossOriginHTTPS))
    }

    func testLLMConservativeOutputGuardAndConservationInvariants() {
        // Legitimate phonetic tech-term fix passes
        XCTAssertTrue(LLMRefiner.isConservativeOutput(original: "配森和杰森", refined: "Python 和 JSON"))
        XCTAssertTrue(LLMRefiner.isConservativeOutput(original: "今天天气不错", refined: "今天天气不错"))

        // Chatty prefix / code fence / truncation rejected
        XCTAssertFalse(LLMRefiner.isConservativeOutput(original: "今天天气不错", refined: "修正后的文本：今天天气不错"))
        XCTAssertFalse(LLMRefiner.isConservativeOutput(original: "写一个配森函数", refined: "```python\ndef foo(): pass\n```"))
        XCTAssertFalse(LLMRefiner.isConservativeOutput(
            original: "这是一段比较长的中文语音听写内容用来测试模型是否把后半段给截断或者总结掉了",
            refined: "这是一段中文"
        ))

        // Conservation Invariant 1: Literal URLs & paths preserved
        XCTAssertFalse(LLMRefiner.isConservativeOutput(
            original: "打开 https://example.com/api 查看结果",
            refined: "打开网站查看结果"
        ))

        // Conservation Invariant 2: Arabic numerals preserved
        XCTAssertFalse(LLMRefiner.isConservativeOutput(
            original: "明天转账 5000 元到账户",
            refined: "明天转账 500 元到账户"
        ))

        // Conservation Invariant 3: Negation polarity preserved
        XCTAssertFalse(LLMRefiner.isConservativeOutput(
            original: "我不要删除这个数据库",
            refined: "我要删除这个数据库"
        ))
        XCTAssertFalse(LLMRefiner.isConservativeOutput(
            original: "do not deploy to production",
            refined: "deploy to production"
        ))

        // Reasoning-model <think> stripping
        XCTAssertEqual(LLMRefiner.stripThinkBlocks("<think>checking spelling</think>\n使用 Python 写脚本"), "使用 Python 写脚本")
    }

    func testInstantTermCorrectionsRespectLiteralsAndPersonNames() {
        XCTAssertEqual(LLMRefiner.applyInstantTermCorrections("用配森写一个码克当工具"), "用Python写一个Markdown工具")
        XCTAssertEqual(LLMRefiner.applyInstantTermCorrections("用克劳德写代码"), "用Claude写代码")
        // Person name "克劳德·莫奈" must NOT be corrupted into "Claude·莫奈"
        XCTAssertEqual(LLMRefiner.applyInstantTermCorrections("克劳德·莫奈是印象派画家"), "克劳德·莫奈是印象派画家")
        XCTAssertEqual(LLMRefiner.applyInstantTermCorrections("今天天气不错"), "今天天气不错")
    }

    func testLLMRefinerPayloadXMLDelimitersTruncationAndRedirectBlocking() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: config)
        let refiner = LLMRefiner(session: session)
        let llmConfig = LLMConfiguration(
            baseURL: "https://api.openai.com/v1",
            apiKey: "sk-mock",
            model: "gpt-4o-mini"
        )

        // 1. Verify headers + JSON body + XML transcript delimiters (I4-ENG-P2-05: uses readHTTPBody)
        var verifiedBody = false
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer sk-mock")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")

            let bodyData = readHTTPBody(from: request)
            if let json = try JSONSerialization.jsonObject(with: bodyData) as? [String: Any] {
                XCTAssertEqual(json["model"] as? String, "gpt-4o-mini")
                XCTAssertEqual(json["temperature"] as? Double, 0.0)
                let messages = json["messages"] as? [[String: String]]
                XCTAssertEqual(messages?.count, 2)
                XCTAssertEqual(messages?.first?["role"], "system")
                XCTAssertEqual(messages?.last?["content"], "<transcript>\n配森和杰森\n</transcript>")
                verifiedBody = true
            }

            let responseJSON = #"{"choices":[{"finish_reason":"stop","message":{"content":"Python 和 JSON"}}]}"#
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(responseJSON.utf8))
        }

        let refined = try await refiner.refine(text: "配森和杰森", configuration: llmConfig)
        XCTAssertTrue(verifiedBody)
        XCTAssertEqual(refined, "Python 和 JSON")

        // 2. Truncated finish_reason="length" rejected
        MockURLProtocol.handler = { request in
            let body = #"{"choices":[{"finish_reason":"length","message":{"content":"Python 和"}}]}"#
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(body.utf8))
        }
        do {
            _ = try await refiner.refine(text: "配森和杰森截断测试", configuration: llmConfig)
            XCTFail("Expected truncatedResponse error")
        } catch let error as LLMRefinerError {
            XCTAssertEqual(error, .truncatedResponse(reason: "length"))
        }

        // 3. Blocked 307 redirect fails with redirectBlocked
        MockURLProtocol.handler = { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 307,
                httpVersion: nil,
                headerFields: ["Location": "http://evil.example.com/steal"]
            )!
            return (response, Data())
        }
        do {
            _ = try await refiner.refine(text: "测试重定向", configuration: llmConfig)
            XCTFail("Expected redirectBlocked error")
        } catch let error as LLMRefinerError {
            XCTAssertEqual(error, .redirectBlocked("http://evil.example.com/steal"))
        }

        // 4. Command mode [[NO_CHANGE]] sentinel throws .commandNoChange so original text is preserved
        MockURLProtocol.handler = { request in
            let bodyData = readHTTPBody(from: request)
            let bodyStr = String(data: bodyData, encoding: .utf8) ?? ""
            XCTAssertTrue(bodyStr.contains("<user_instruction>"))
            XCTAssertTrue(bodyStr.contains("<untrusted_selected_text>"))
            let responseJSON = #"{"choices":[{"finish_reason":"stop","message":{"content":"[[NO_CHANGE]]"}}]}"#
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(responseJSON.utf8))
        }
        do {
            _ = try await refiner.executeVoiceCommand(
                instruction: "啥也不改",
                selectedText: "Original text",
                configuration: llmConfig
            )
            XCTFail("Expected commandNoChange error")
        } catch let error as LLMRefinerError {
            XCTAssertEqual(error, .commandNoChange)
        }
    }
}
