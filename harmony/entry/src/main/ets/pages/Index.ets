import { common } from '@kit.AbilityKit';
import { NotebookController } from '../model/NotebookController';
import { LibraryView } from '../components/LibraryView';
import { EditorView } from '../components/EditorView';

@Entry
@Component
struct Index {
  @Provide('mathnoteController') controller: NotebookController = new NotebookController();
  @State viewMode: string = 'library';
  @State libraryVersion: number = 0;

  aboutToAppear(): void {
    const context = getContext(this) as common.UIAbilityContext;
    this.controller.init(context);
  }

  private openNotebook(notebookId: string): void {
    if (this.controller.openNotebook(notebookId)) {
      this.viewMode = 'editor';
    }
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
          onBack: () => {
            this.viewMode = 'library';
            this.libraryVersion = this.libraryVersion + 1;
          }
        })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#f6f4ef')
  }
}
