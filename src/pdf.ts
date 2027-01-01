import type { PDFDocumentProxy } from 'pdfjs-dist'
import PdfWorker from 'pdfjs-dist/build/pdf.worker.min.mjs?worker'
import { PAGE_WIDTH } from './ink/engine'
import type { Rect } from './ink/types'

export interface PdfSource {
  id: string
  name: string
  document: PDFDocumentProxy
  /** 原始文件字节，保存 .mnote 时原样打包，不重压缩 */
  data: Uint8Array
}

export function releasePdf(pdf: PdfSource): void {
  void pdf.document.loadingTask.destroy().catch(() => {})
}

export async function loadPdf(
  data: Uint8Array,
  name: string,
  id: string = crypto.randomUUID(),
): Promise<PdfSource> {
  if (data.byteLength > 200 * 1024 * 1024) throw new Error('PDF 文件不能超过 200 MB')
  // Opening the library or a handwritten notebook doesn't need a PDF worker.
  const { getDocument, GlobalWorkerOptions } = await import('pdfjs-dist')
  GlobalWorkerOptions.workerPort ??= new PdfWorker()
  // Transfer only the copy; the notebook needs the original bytes for saving.
  const resources = new URL(import.meta.env.DEV ? './node_modules/pdfjs-dist/' : './pdfjs/', document.baseURI).href
  const task = getDocument({
    data: data.slice(),
    cMapUrl: resources + 'cmaps/',
    cMapPacked: true,
    standardFontDataUrl: resources + 'standard_fonts/',
    iccUrl: resources + 'iccs/',
    wasmUrl: resources + 'wasm/',
    // file: resources go through PDF.js's DOM binary loader (XHR).
    useWorkerFetch: location.protocol !== 'file:',
  })
  try {
    const document = await task.promise
    if (!document.numPages || document.numPages > 2000) throw new Error('请导入 1 至 2000 页的 PDF')
    return { id, name, document, data }
  } catch (error) {
    await task.destroy().catch(() => {})
    throw error
  }
}

export async function getPdfPageSize(
  document: PDFDocumentProxy,
  pageNumber: number,
  targetWidth = PAGE_WIDTH,
): Promise<{ width: number; height: number }> {
  const page = await document.getPage(pageNumber)
  const viewport = page.getViewport({ scale: 1 })
  const height = (viewport.height / viewport.width) * targetWidth
  if (!Number.isFinite(height) || height <= 0) throw new Error(`PDF 第 ${pageNumber} 页尺寸无效`)
  return {
    width: targetWidth,
    height,
  }
}

/**
 * 把 PDF 页的指定文档区域画进已有 canvas。
 * canvas 由调用方按 rect * scale 设置好尺寸；PDF 变换与手写笔迹使用同一套文档坐标。
 */
export async function renderPdfRegion(
  source: PdfSource,
  pageNumber: number,
  documentWidth: number,
  rect: Rect,
  scale: number,
  canvas: HTMLCanvasElement,
  signal?: AbortSignal,
): Promise<void> {
  signal?.throwIfAborted()
  const page = await source.document.getPage(pageNumber)
  signal?.throwIfAborted()
  const baseViewport = page.getViewport({ scale: 1 })
  // PDF 点 → 文档坐标的倍率，再叠加输出缩放倍率
  const docScale = documentWidth / baseViewport.width
  const pixelScale = docScale * scale
  const viewport = page.getViewport({ scale: pixelScale })
  const context = canvas.getContext('2d')
  if (!context) throw new Error('无法创建 PDF 画布')

  // pdf.js 的 transform 在 viewport 之后应用，单位是输出像素。
  // rect 是文档坐标，而 1 文档像素 = scale 输出像素，所以不能用 pixelScale 偏移，
  // 否则 PDF 背景会比手写笔迹多偏移 (docScale - 1) * rect。
  const task = page.render({
    canvas,
    canvasContext: context,
    viewport,
    transform: [1, 0, 0, 1, -rect.x * scale, -rect.y * scale],
    background: '#ffffff',
  })
  const cancel = () => task.cancel()
  signal?.addEventListener('abort', cancel, { once: true })
  try {
    await task.promise
  } finally {
    signal?.removeEventListener('abort', cancel)
  }
}
