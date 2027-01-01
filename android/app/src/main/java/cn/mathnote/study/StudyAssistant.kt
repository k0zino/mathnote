package cn.mathnote.study

import android.content.Context
import androidx.compose.runtime.*
import cn.mathnote.ink.QuestionClip
import kotlinx.coroutines.*

/** Both conversations use the same credential, never the same chat state. */
internal class StudyAccount(context: Context, scope: CoroutineScope) {
    private val settings = StudySettings(context)
    var service by mutableStateOf(StudyService.presets.values.first())
        private set
    var ready by mutableStateOf(false)
        private set

    init {
        scope.launch {
            service = withContext(Dispatchers.IO) { settings.load() }
            ready = true
        }
    }

    suspend fun configure(value: StudyService) {
        withContext(Dispatchers.IO) { settings.save(value) }
        service = value
    }
}

internal fun studyContext(turns: List<StudyTurn>, reference: StudyTurn?) =
    if (reference == null) turns.takeLast(3) else listOf(reference) + turns.takeLast(2)

/** In-memory conversation owned by the open editor, retained on rotation. */
internal class StudyAssistant(private val account: StudyAccount, private val scope: CoroutineScope) {
    val service get() = account.service
    val ready get() = account.ready
    var clip by mutableStateOf<QuestionClip?>(null)
    var reference by mutableStateOf<StudyTurn?>(null)
    var locate by mutableStateOf<StudyTurn?>(null)
    var draft by mutableStateOf("")
    var turns by mutableStateOf(emptyList<StudyTurn>())
        private set
    var pending by mutableStateOf<String?>(null)
        private set
    var error by mutableStateOf<String?>(null)
    var showSettings by mutableStateOf(false)
    private var call: StudyCall? = null
    private var job: Job? = null

    suspend fun configure(value: StudyService) {
        account.configure(value)
        error = null
        showSettings = false
    }

    fun send() {
        if (!ready || pending != null || (draft.isBlank() && clip == null)) return
        if (service.key.isBlank()) { showSettings = true; return }
        val text = draft.trim().ifEmpty { "请分步讲解这道题。" }
        val config = service
        val selection = clip
        val history = turns
        val context = studyContext(history, reference)
        val request = StudyCall()
        call = request
        error = null
        pending = text
        job = scope.launch {
            try {
                val answer = withContext(Dispatchers.IO) { request.answer(config, text, context, selection) }
                turns = history + StudyTurn(text, answer, selection?.source)
                draft = ""
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                if (isActive) error = (e as? StudyError)?.message ?: "连接失败，请检查网络后重试"
            } finally {
                if (call === request) { pending = null; call = null; job = null }
            }
        }
    }

    fun stop() {
        job?.cancel()
        val request = call
        call = null
        job = null
        pending = null
        if (request != null) scope.launch(Dispatchers.IO) { request.cancel() }
    }

    fun clear() {
        stop()
        turns = emptyList()
        draft = ""
        error = null
        clip = null
        reference = null
        locate = null
        showSettings = false
    }
}
