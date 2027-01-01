import { QuestionClip } from '../ink/QuestionSelection';
import { PRESETS, StudyCall, StudyError, StudyService, StudyTurn, loadService, saveService } from './StudyService';

@Observed
export class StudyAccount {
  service: StudyService = PRESETS[0];
  ready: boolean = false;
  error: string = '';

  async load(): Promise<void> {
    try {
      this.service = await loadService();
    } catch (err) {
      this.error = (err as Error).message;
    }
    this.ready = true;
  }

  async configure(service: StudyService): Promise<void> {
    await saveService(service);
    this.service = service;
    this.error = '';
  }

}

export enum StudyPage {
  Conversation, Settings, Preview, Confirm
}

// The two windows share a service, but own separate in-memory conversations.
// Neither drafts nor conversations are part of the saved notebook.
@Observed
export class StudyAssistant {
  draft: string = '';
  pending: string = '';
  error: string = '';
  turns: StudyTurn[] = [];
  reference?: StudyTurn;
  locate: number = -1;
  clip?: QuestionClip;
  page: StudyPage = StudyPage.Conversation;
  private call?: StudyCall;

  async send(service: StudyService): Promise<void> {
    if (this.pending || !service.key || (!this.draft.trim() && !this.clip)) {
      return;
    }
    const request = new StudyCall();
    const text = this.draft.trim() || '请分步讲解这道题。';
    const selected = this.clip;
    this.pending = text;
    this.error = '';
    this.call = request;
    try {
      const context = this.reference ? [this.reference].concat(this.turns.slice(-2)) : this.turns.slice(-3);
      const answer = await request.answer(service, text, context, selected);
      if (this.call === request) {
        this.turns = this.turns.concat(new StudyTurn(text, answer, selected?.source));
        this.draft = '';
      }
    } catch (err) {
      if (this.call === request) {
        this.error = err instanceof StudyError ? err.message : '连接失败，请检查网络后重试';
      }
    } finally {
      if (this.call === request) {
        this.pending = '';
        this.call = undefined;
      }
    }
  }

  stop(): void {
    const request = this.call;
    this.call = undefined;
    this.pending = '';
    request?.cancel();
  }

  clear(): void {
    this.stop();
    this.draft = '';
    this.clip = undefined;
    this.reference = undefined;
    this.locate = -1;
    this.page = StudyPage.Conversation;
    this.turns = [];
    this.error = '';
  }
}
