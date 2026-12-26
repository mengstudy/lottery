package com.lottery.analyzer.data.ai

import com.lottery.analyzer.data.model.AiAnalysisMode
import com.lottery.analyzer.data.model.AiConfig
import com.lottery.analyzer.data.model.AiProvider
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Test

class AiGenerationRequestOptionsTest {
    @Test fun localFusionUsesLowReasoningOnlyForDeepSeekFlash() {
        val deepSeek = AiConfig(provider = AiProvider.DEEPSEEK, modelName = "deepseek-flash")
        val localOptions = AiGenerationRequestOptions.forRequest(deepSeek, AiAnalysisMode.LOCAL_RECOMMEND_FUSION)
        assertEquals(8192, localOptions["max_tokens"])
        assertEquals("low", localOptions["reasoning_effort"])

        val ordinaryOptions = AiGenerationRequestOptions.forRequest(deepSeek, AiAnalysisMode.HEART_FUSION)
        assertEquals(8192, ordinaryOptions["max_tokens"])
        assertFalse(ordinaryOptions.containsKey("reasoning_effort"))

        val customModel = AiGenerationRequestOptions.forRequest(
            deepSeek.copy(modelName = "deepseek-chat"), AiAnalysisMode.LOCAL_RECOMMEND_FUSION
        )
        assertFalse(customModel.containsKey("reasoning_effort"))
    }

    @Test fun blankTruncatedCompletionGetsClearFailureButPartialContentIsPreserved() {
        assertEquals("模型输出上限被思考内容占满，未返回推荐正文。请重试；若仍失败，请换用非思考模型。", emptyCompletionFailure("length", "  "))
        assertNull(emptyCompletionFailure("length", "【推荐第1注】..."))
        assertNull(emptyCompletionFailure("stop", ""))
    }
}
