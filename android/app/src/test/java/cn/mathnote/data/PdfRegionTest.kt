package cn.mathnote.data

import org.junit.Assert.*
import org.junit.Test
import kotlin.math.ceil

class PdfRegionTest {
    @Test fun aPreviewOrAnOffscreenPageDoesNotNeedAnotherBitmap() {
        assertNull(PdfRegion.visible(10f, 10f, 1700f, 2560f, 1800, 1200))
        assertNull(PdfRegion.visible(0f, 0f, 8000f, 11000f, 0, 1200))
        assertNull(PdfRegion.visible(-8000f, 0f, 8000f, 11000f, 1800, 1200))
        assertNull(PdfRegion.visible(1800f, 0f, 8000f, 11000f, 1800, 1200))
        assertNull(PdfRegion.visible(0f, 1200f, 8000f, 11000f, 1800, 1200))
    }

    @Test fun fractionalPositionCoversVisiblePixelsAndClipsToPageEdges() {
        val r = PdfRegion.visible(-330.3f, -350.6f, 6560f, 9280f, 640, 360)!!
        assertEquals(PdfRegion(6560f, 9280f, 328, 348, 645, 365), r)
        val edge = PdfRegion.visible(122f, -9210.5f, 6560f, 9280f, 640, 360)!!
        assertEquals(0, edge.x)
        assertEquals(520, edge.width)
        assertEquals(9280, edge.y + edge.height)
    }

    @Test fun veryLargeScreensKeepThePaperTransformAndBoundedMemory() {
        for ((w, h) in listOf(2560 to 1600, 5120 to 2880, 8240 to 2400, 3000 to 5400)) {
            val r = PdfRegion.visible(-9451.5f, -12502.25f, 24000f, 36000f, w, h)!!
            val factor = r.fullWidth / 24000f
            assertEquals(factor, r.fullHeight / 36000f, .0001f)
            assertTrue(r.width * r.height < 4_850_000)
            assertTrue(maxOf(r.width, r.height) <= 4005)
            assertTrue(r.x <= 9451.5f * factor && r.y <= 12502.25f * factor)
            assertTrue(r.x + r.width >= ceil((9451.5f + w) * factor))
            assertTrue(r.y + r.height >= ceil((12502.25f + h) * factor))
        }
    }
}
