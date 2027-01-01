package cn.mathnote.study

import org.junit.Assert.*
import org.junit.Test

class StudyServiceTest {
    @Test fun allowsHttpsChatEndpoints() {
        StudyService.presets.values.forEach { assertTrue(it.valid()) }
        assertTrue(StudyService("https://example.org:443/compatible/v1", "model").valid())
    }

    @Test fun rejectsUrlsThatCanLeakKeysOrMisrouteImages() {
        for (url in listOf("http://example.org", "https://a@example.org/v1", "https:///v1",
            "https://example.org/#v1", "https://example.org/v1?key=example", "file:///tmp")) {
            assertFalse(url, StudyService(url, "model").valid())
        }
        assertFalse(StudyService("https://example.org", " ", "key").valid())
        assertFalse(StudyService("https://example.org", "model", "secret\nheader").valid())
    }
}
