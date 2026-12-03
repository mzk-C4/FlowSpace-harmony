import { pasteboard } from '@kit.BasicServicesKit';
import { appSymbol, brandMark } from './Controls';
import { DocumentSummary, LearningResource } from '../domain/MindMap';
import { VIDEO_CATEGORIES, VIDEO_RESOURCES, VIDEO_VERIFICATION, VideoVerification, findVideos } from '../data/VideoCatalog';

interface HomeExample {
  title: string;
  instruction: string;
}

const HOME_EXAMPLES: HomeExample[] = [
  { title: '期末复习', instruction: '为信号与系统做一张复习导图。一级分支为信号分类、线性时不变系统、卷积、傅里叶变换、拉普拉斯变换和采样。每个一级分支最多两个子节点，全图最多三层。把关键公式及适用条件、易错点放进简短备注。' },
  { title: '算法梳理', instruction: '为算法与数据结构做一张导图，一级为数组与链表、树与图、排序、搜索、贪心和动态规划。每个分支最多两个子节点，全图最多三层。用简短备注写一个适用场景和复杂度的适用条件。' },
  { title: '项目拆解', instruction: '把智能温控系统课程设计整理成导图。一级为需求、软硬件设计、控制逻辑、测试和答辩。每个分支列出最多两项可交付成果，全图最多三层。验收依据放进备注。' }
];

class HomeVideoSource implements IDataSource {
  private items: LearningResource[] = VIDEO_RESOURCES.slice();
  private listeners: DataChangeListener[] = [];

  totalCount(): number { return this.items.length; }
  getData(index: number): LearningResource { return this.items[index]; }
  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) { this.listeners.push(listener); }
  }
  unregisterDataChangeListener(listener: DataChangeListener): void {
    const index: number = this.listeners.indexOf(listener);
    if (index >= 0) { this.listeners.splice(index, 1); }
  }
  filter(category: string): void {
    this.items = findVideos(category);
    this.listeners.forEach((listener: DataChangeListener) => listener.onDataReloaded());
  }
}

// API 24. All application actions are delegated to the shared shell.
@ComponentV2
export struct HomePage {
  @Param documents: DocumentSummary[] = [];
  @Param busy: boolean = false;
  @Param draft: string = '';
  @Param generating: boolean = false;
  @Param generationProgress: string = '';
  @Param generationError: string = '';
  @Param canCancel: boolean = false;
  @Event onDraftChange: (text: string) => void = (_text: string): void => {};
  @Event onGenerate: (text: string) => void = (_text: string): void => {};
  @Event onCancel: () => void = (): void => {};
  @Event onConnectionSettings: () => void = (): void => {};
  @Event onDismissGenerationFeedback: () => void = (): void => {};
  @Event onOpenDocument: (id: string) => void = (_id: string): void => {};
  @Event onNewMap: () => void = (): void => {};
  @Event onOpenResource: (resource: LearningResource) => void = (_resource: LearningResource): void => {};
  @Event onOpenExample: () => void = () => {};
  @Local longText: boolean = false;
  @Local pasting: boolean = false;
  @Local pasteError: string = '';
  @Local category: string = '全部';
  @Local expandedVideoId: string = '';
  private videoSource: HomeVideoSource = new HomeVideoSource();
  private pageScroller: Scroller = new Scroller();
  private categories: string[] = VIDEO_CATEGORIES;

  private recentDocuments(): DocumentSummary[] {
    return this.documents.slice().sort((left: DocumentSummary, right: DocumentSummary) =>
      right.updatedAt.localeCompare(left.updatedAt)).slice(0, 3);
  }

  private dateLabel(value: string): string {
    const date: Date = new Date(value);
    if (Number.isNaN(date.getTime())) { return '最近更新'; }
    return (date.getMonth() + 1).toString() + '月' + date.getDate().toString() + '日更新';
  }

  private videoCountFor(category: string): number {
    return findVideos(category).length;
  }

  private videoDirectionCount(): number {
    return VIDEO_CATEGORIES.length - 1;
  }

  // 登记缺项时退回共享字段并明确标注，不编造机构、主讲或核验日期。
  private videoVerification(resource: LearningResource): VideoVerification {
    const meta: VideoVerification | undefined = VIDEO_VERIFICATION[resource.id];
    if (meta === undefined) {
      return { videoId: resource.id, provider: resource.source, instructor: '以官方课程页为准',
        access: '以官方课程页的访问说明为准', fitFor: resource.description, verifiedAt: '未登记' };
    }
    return meta;
  }

  private overLimit(): number {
    return this.draft.length > 20000 ? this.draft.length - 20000 : 0;
  }

  private updateDraft(text: string): void {
    this.pasteError = '';
    this.onDraftChange(text);
  }

  private async pasteDraft(): Promise<void> {
    if (this.busy || this.pasting) { return; }
    const original: string = this.draft;
    this.pasting = true;
    this.pasteError = '';
    try {
      const data: pasteboard.PasteData = await pasteboard.getSystemPasteboard().getData();
      if (this.busy || original !== this.draft) { return; }
      const text: string = data.getPrimaryText();
      if (!text || text.trim().length === 0) {
        this.pasteError = '剪贴板里没有文字。';
        return;
      }
      this.longText = true;
      this.updateDraft(original.length > 0 ? original + '\n\n' + text : text);
    } catch (_) {
      this.pasteError = '粘贴未完成，请复制文字后再试。';
    } finally {
      this.pasting = false;
    }
  }

  private generate(): void {
    if (this.busy || this.draft.trim().length === 0 || this.overLimit() > 0) { return; }
    this.getUIContext().getFocusController().clearFocus();
    this.onGenerate(this.draft);
  }

  @Builder
  private header() {
    Row({ space: 10 }) {
      Stack() { brandMark() }
        .width(54).height(54).borderRadius(16).backgroundColor($r('app.color.fs_soft'))
        .accessibilityLevel('no')
      Column({ space: 3 }) {
        Text('FlowSpace').fontSize(29).fontWeight(FontWeight.Bold).fontColor($r('app.color.fs_text'))
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text('AI 思维导图').fontSize(14).fontColor($r('app.color.fs_muted'))
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Button('手动创建', { type: ButtonType.Normal }).height(44).padding({ left: 6, right: 0 })
        .fontSize(14).fontWeight(FontWeight.Medium).fontColor($r('app.color.fs_accent'))
        .backgroundColor(Color.Transparent).enabled(!this.busy)
        .onClick(() => this.onNewMap()).id('home-new')
    }.width('100%').padding({ top: 18, bottom: 2 })
  }

  @Builder
  private generationStatus() {
    if (this.generating) {
      Row({ space: 8 }) {
        LoadingProgress().width(18).height(18).color($r('app.color.fs_accent'))
        Text(this.generationProgress || '正在生成导图…').fontSize(14).fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.fs_accent')).layoutWeight(1)
        if (this.canCancel) {
          Button('取消', { type: ButtonType.Normal }).height(44).fontSize(14).backgroundColor(Color.Transparent)
            .fontColor($r('app.color.fs_accent')).accessibilityText('取消生成')
            .id('home-cancel').onClick(() => this.onCancel())
        }
      }.width('100%').padding(12).borderRadius(14).backgroundColor($r('app.color.fs_soft'))
        .id('home-generate-status')
    } else if (this.generationError.length > 0) {
      Column({ space: 2 }) {
        Text(this.generationError).fontSize(14).fontWeight(FontWeight.Medium).width('100%')
          .fontColor(this.generationError.startsWith('已取消生成') ? $r('app.color.fs_muted') : $r('app.color.fs_danger'))
          .id('home-generation-error')
        if (!this.generationError.startsWith('已取消生成')) {
          Text('草稿已保留，可以重新生成。')
            .fontSize(12).lineHeight(18).fontColor($r('app.color.fs_muted')).width('100%')
        }
        Row({ space: 8 }) {
          if (/配置|连接|鉴权|HTTP 503/.test(this.generationError)) {
            Button('后端设置', { type: ButtonType.Normal }).height(44).padding({ left: 0, right: 8 })
              .fontSize(14).fontColor($r('app.color.fs_accent')).backgroundColor(Color.Transparent)
              .id('home-connection-settings').onClick(() => this.onConnectionSettings())
          }
          Blank()
          Button('知道了', { type: ButtonType.Normal }).height(44).padding({ left: 8, right: 0 })
            .fontSize(14).fontColor($r('app.color.fs_muted')).backgroundColor(Color.Transparent)
            .accessibilityText('关闭生成提示').onClick(() => this.onDismissGenerationFeedback())
        }.width('100%')
      }.width('100%').padding(12).borderRadius(14).backgroundColor($r('app.color.fs_surface'))
        .id('home-generate-failed')
    }
  }

  @Builder
  private inputMode(label: string, longText: boolean) {
    Button(label, { type: ButtonType.Normal }).height(44).layoutWeight(1).borderRadius(10)
      .fontSize(15).fontWeight(this.longText === longText ? FontWeight.Medium : FontWeight.Regular)
      .backgroundColor(this.longText === longText ? $r('app.color.fs_surface') : Color.Transparent)
      .fontColor(this.longText === longText ? $r('app.color.fs_text') : $r('app.color.fs_muted'))
      .accessibilityText(label + (this.longText === longText ? '，已选中' : ''))
      .enabled(!this.busy).onClick(() => { this.longText = longText; })
  }

  @Builder
  private composer() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Row({ space: 3 }) {
          this.inputMode('主题', false)
          this.inputMode('长文', true)
        }.layoutWeight(1).padding(3).borderRadius(13).backgroundColor($r('app.color.fs_group'))
        PasteButton({ icon: PasteIconStyle.LINES, text: PasteDescription.PASTE, buttonType: ButtonType.Normal })
          .height(44).borderRadius(12).padding({ left: 10, right: 10 }).fontSize(14)
          .backgroundColor($r('app.color.fs_soft')).fontColor($r('app.color.fs_accent')).iconColor($r('app.color.fs_accent'))
          .enabled(!this.busy && !this.pasting).id('home-paste')
          .onClick((_event: ClickEvent, result: PasteButtonOnClickResult) => {
            if (result === PasteButtonOnClickResult.SUCCESS) { this.pasteDraft(); }
            else { this.pasteError = '粘贴未完成，请再试一次。'; }
          })
      }.width('100%')
      TextArea({ text: this.draft, placeholder: this.longText ? '粘贴要整理的笔记、文章或会议记录…' : '输入主题，例如，信号与系统复习提纲。' })
        .width('100%').height(this.longText ? 180 : 104).padding({ top: 12, left: 6, right: 6, bottom: 6 })
        .fontSize(17).fontColor($r('app.color.fs_text')).placeholderColor($r('app.color.fs_muted'))
        .backgroundColor(Color.Transparent).enabled(!this.busy)
        .accessibilityText('输入主题或长文，最多两万字').id('home-input')
        .onChange((value: string) => this.updateDraft(value))
      if (this.pasteError) {
        Text(this.pasteError).fontSize(14).fontColor($r('app.color.fs_danger')).width('100%').id('home-paste-error')
      }
      if (this.draft.length > 0) {
        Row() {
          Text(this.overLimit() > 0 ? this.draft.length + ' / 20,000 · 超出 ' + this.overLimit() + ' 字' : this.draft.length + ' / 20,000')
            .fontSize(13).fontColor(this.overLimit() > 0 ? $r('app.color.fs_danger') : $r('app.color.fs_muted'))
          Blank()
          Button('清空', { type: ButtonType.Normal }).height(44).fontSize(14).backgroundColor(Color.Transparent)
            .fontColor($r('app.color.fs_muted')).enabled(!this.busy).onClick(() => this.updateDraft(''))
        }.width('100%')
      }
      if (this.overLimit() > 0) {
        Text('已保留这段输入。请缩短至 20,000 字以内再生成。')
          .fontSize(14).fontColor($r('app.color.fs_danger')).width('100%').id('home-over-limit')
      }
      Divider().color($r('app.color.fs_border')).strokeWidth(0.5)
      Button({ type: ButtonType.Normal }) {
        Row({ space: 8 }) {
          appSymbol($r('sys.symbol.wand_and_stars'), 20, $r('app.color.fs_on_accent'))
          Text(this.generating ? '生成中…' : '生成导图').fontColor($r('app.color.fs_on_accent')).fontSize(17).fontWeight(FontWeight.Bold)
        }
      }.width('100%').constraintSize({ minHeight: 48 }).borderRadius(12).padding(10)
        .backgroundColor($r('app.color.fs_accent')).accessibilityText('生成思维导图').id('home-generate')
        .enabled(!this.busy && this.draft.trim().length > 0 && this.draft.length <= 20000).onClick(() => this.generate())
      this.generationStatus()
    }.width('100%').padding(16).borderRadius(22).backgroundColor($r('app.color.fs_group'))
      .border({ width: 0.5, color: $r('app.color.fs_border') })
  }

  @Builder
  private examples() {
    Column({ space: 6 }) {
      Text('示例主题').fontSize(13).fontWeight(FontWeight.Medium).fontColor($r('app.color.fs_muted')).width('100%')
      Row({ space: 8 }) {
        ForEach(HOME_EXAMPLES, (example: HomeExample) => {
          Button(example.title, { type: ButtonType.Normal }).layoutWeight(1).constraintSize({ minHeight: 44 })
            .fontSize(14).borderRadius(13).fontColor($r('app.color.fs_accent')).backgroundColor($r('app.color.fs_soft'))
            .enabled(!this.busy).onClick(() => { this.updateDraft(example.instruction); this.longText = false; })
        }, (example: HomeExample) => example.title)
      }.width('100%')
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  private recent() {
    Column({ space: 8 }) {
      Text('最近导图').fontSize(22).fontWeight(FontWeight.Bold).fontColor($r('app.color.fs_text')).width('100%')
      Column() {
        if (this.documents.length === 0) {
          Text('创建或打开过的导图会出现在这里。')
            .fontSize(15).lineHeight(23).fontColor($r('app.color.fs_muted')).width('100%').padding(16)
        } else {
          ForEach(this.recentDocuments(), (doc: DocumentSummary, index: number) => {
            if (index > 0) { Divider().color($r('app.color.fs_border')).margin({ left: 60 }) }
            Button({ type: ButtonType.Normal }) {
              Row({ space: 10 }) {
                Stack() { appSymbol($r('sys.symbol.rectangle_3_group'), 20, $r('app.color.fs_accent')) }
                  .width(36).height(36).borderRadius(10).backgroundColor($r('app.color.fs_soft'))
                Column({ space: 3 }) {
                  Text(doc.title).fontSize(16).fontWeight(FontWeight.Medium).fontColor($r('app.color.fs_text'))
                    .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(doc.nodeCount + ' 个节点 · ' + this.dateLabel(doc.updatedAt)).fontSize(13).fontColor($r('app.color.fs_muted'))
                }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                appSymbol($r('sys.symbol.chevron_right'), 14, $r('app.color.fs_muted'))
              }.width('100%')
            }.width('100%').height('auto').padding(12).backgroundColor(Color.Transparent)
              .enabled(!this.busy).onClick(() => this.onOpenDocument(doc.documentId))
          }, (doc: DocumentSummary) => doc.documentId + ':' + doc.updatedAt)
        }
      }.width('100%').borderRadius(16).clip(true).backgroundColor($r('app.color.fs_surface'))
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  @Builder
  private exampleLink() {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 12 }) {
        Stack() { appSymbol($r('sys.symbol.rectangle_3_group'), 24, $r('app.color.fs_accent')) }
          .width(44).height(44).backgroundColor($r('app.color.fs_soft')).borderRadius(12)
        Column({ space: 4 }) {
          Text('打开示例导图').fontSize(13).fontColor($r('app.color.fs_accent'))
          Text('信号与系统').fontSize(17).fontWeight(FontWeight.Medium).fontColor($r('app.color.fs_text'))
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        appSymbol($r('sys.symbol.chevron_right'), 14, $r('app.color.fs_muted'))
      }.width('100%')
    }.width('100%').height('auto').constraintSize({ minHeight: 72 }).padding(12).borderRadius(18)
      .backgroundColor($r('app.color.fs_group')).border({ width: 0.5, color: $r('app.color.fs_border') })
      .enabled(!this.busy).accessibilityText('打开可编辑的本地示例导图').id('home-example').onClick(() => this.onOpenExample())
  }

  @Builder
  private videoHeader() {
    Column({ space: 8 }) {
      Row() {
        Text('工科视频').fontSize(23).fontWeight(FontWeight.Bold).fontColor($r('app.color.fs_text')).layoutWeight(1)
        Text(this.category === '全部' ? VIDEO_RESOURCES.length + ' 门 · ' + this.videoDirectionCount() + ' 个方向' :
          this.category + ' · ' + this.videoCountFor(this.category) + ' 门')
          .fontSize(14).fontColor($r('app.color.fs_muted')).id('home-video-count')
      }.width('100%')
      Scroll() {
        Row({ space: 6 }) {
          ForEach(this.categories, (item: string) => {
            Button(item, { type: ButtonType.Normal }).height(44).padding({ left: 13, right: 13 }).borderRadius(12).fontSize(14)
              .fontColor(this.category === item ? $r('app.color.fs_on_accent') : $r('app.color.fs_text'))
              .backgroundColor(this.category === item ? $r('app.color.fs_accent') : $r('app.color.fs_surface'))
              .accessibilityText(item + (this.category === item ? '，已筛选' : '，筛选视频'))
              .onClick(() => { this.category = item; this.expandedVideoId = ''; this.videoSource.filter(item); })
          }, (item: string) => item)
        }
      }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off).width('100%')
      Text('均为官方免费公开课程链接；视频在原站观看，公开视频不代表可下载或再分发。')
        .fontSize(12).lineHeight(18).fontColor($r('app.color.fs_muted')).width('100%')
    }.alignItems(HorizontalAlign.Start).width('100%')
  }

  // 详情统一使用“标签—值”信息行，八门课程字段对齐，便于逐项核对来源与访问条件。
  @Builder
  private infoRow(label: string, value: string) {
    Row({ space: 10 }) {
      Text(label).fontSize(13).fontColor($r('app.color.fs_muted')).width(60)
      Text(value).fontSize(13).lineHeight(20).fontColor($r('app.color.fs_text')).layoutWeight(1)
        .maxLines(4).textOverflow({ overflow: TextOverflow.Ellipsis })
    }.width('100%').alignItems(VerticalAlign.Top)
  }

  @Builder
  private videoCard(resource: LearningResource) {
    Column({ space: 8 }) {
      Button({ type: ButtonType.Normal }) {
        Row({ space: 12 }) {
          appSymbol($r('sys.symbol.play_circle'), 26, $r('app.color.fs_accent'))
          Column({ space: 5 }) {
            Text(resource.title).fontSize(17).fontWeight(FontWeight.Medium).fontColor($r('app.color.fs_text')).width('100%')
            Text(resource.category + ' · ' + resource.language + ' · ' + this.videoVerification(resource).verifiedAt + ' 核验')
              .fontSize(13).fontColor($r('app.color.fs_muted')).width('100%')
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          appSymbol(this.expandedVideoId === resource.id ? $r('sys.symbol.chevron_up') : $r('sys.symbol.chevron_down'), 14, $r('app.color.fs_muted'))
        }.width('100%')
      }.width('100%').height('auto').constraintSize({ minHeight: 48 }).padding(0).backgroundColor(Color.Transparent)
        .accessibilityText(resource.title + '，课程详情')
        .onClick(() => { this.expandedVideoId = this.expandedVideoId === resource.id ? '' : resource.id; })
      if (this.expandedVideoId === resource.id) {
        Divider().color($r('app.color.fs_border'))
        Text(resource.description).fontSize(15).lineHeight(23).fontColor($r('app.color.fs_text')).width('100%')
        Column({ space: 7 }) {
          this.infoRow('提供机构', this.videoVerification(resource).provider)
          this.infoRow('主讲', this.videoVerification(resource).instructor)
          this.infoRow('学科', resource.category)
          this.infoRow('语言', resource.language)
          this.infoRow('访问条件', this.videoVerification(resource).access)
          this.infoRow('使用条件', resource.license)
          this.infoRow('原始链接', resource.url)
          this.infoRow('核验日期', this.videoVerification(resource).verifiedAt)
        }.width('100%').padding({ top: 2, bottom: 2 })
        Text('适合：' + this.videoVerification(resource).fitFor)
          .fontSize(13).lineHeight(20).fontColor($r('app.color.fs_muted')).width('100%')
        Button('前往课程原站', { type: ButtonType.Normal }).height(44).width('100%').borderRadius(12)
          .backgroundColor($r('app.color.fs_soft')).fontColor($r('app.color.fs_accent'))
          .onClick(() => this.onOpenResource(resource))
      }
    }.padding(16).width('100%').alignItems(HorizontalAlign.Start).borderRadius(18).backgroundColor($r('app.color.fs_group'))
  }

  build() {
    List({ space: 16, scroller: this.pageScroller }) {
      ListItem() { this.header() }
      ListItem() { this.composer() }
      ListItem() { this.examples() }
      ListItem() { this.recent() }
      ListItem() { this.exampleLink() }
      ListItem() { this.videoHeader() }
      LazyForEach(this.videoSource, (resource: LearningResource) => {
        ListItem() { this.videoCard(resource) }
      }, (resource: LearningResource) => resource.id)
    }.width('100%').height('100%').padding({ left: 20, right: 20, bottom: 12 })
      .cachedCount(3).scrollBar(BarState.Off).backgroundColor($r('app.color.fs_bg'))
  }
}
