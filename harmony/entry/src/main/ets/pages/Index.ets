import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { NotebookController } from '../model/NotebookController';
import { LibraryView } from '../components/LibraryView';
import { EditorView } from '../components/EditorView';

@Entry
@Component
struct Index {
  @Provide('mathnoteController') controller: NotebookController = new NotebookController();
  @State viewMode: string = 'library';
  @State libraryVersion: number = 0;
  private mainWindow?: window.Window;
  private closeOverlay?: () => boolean;

  aboutToAppear(): void {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.controller.init(context);
    window.getLastWindow(context).then((main: window.Window) => {
      this.mainWindow = main;
      if (this.viewMode === 'editor') {
        this.setStatusBar(false);
      }
    }).catch(() => {});
  }

  // Leave navigation and system gestures available. In a split window the
  // system can retain its own status bar; ArkUI still respects the safe area.
  private setStatusBar(visible: boolean): void {
    this.mainWindow?.setSpecificSystemBarEnabled('status', visible).catch(() => {});
  }

  private openNotebook(notebookId: string): void {
    if (this.controller.openNotebook(notebookId)) {
      this.viewMode = 'editor';
      this.setStatusBar(false);
    }
  }

  private closeNotebook(): void {
    this.viewMode = 'library';
    this.setStatusBar(true);
    this.libraryVersion++;
  }

  onBackPress(): boolean {
    if (this.viewMode !== 'editor') {
      return false;
    }
    if (this.closeOverlay?.()) {
      return true;
    }
    this.closeNotebook();
    return true;
  }

  build() {
    Stack() {
      if (this.viewMode === 'library') {
        LibraryView({
          libraryVersion: this.libraryVersion,
          onOpen: (notebookId: string) => {
            this.openNotebook(notebookId);
          }
        })
      } else {
        EditorView({
          registerBack: (handler?: () => boolean) => { this.closeOverlay = handler; },
          onBack: () => { this.closeNotebook(); }
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('sys.color.background_secondary'))
  }
}
