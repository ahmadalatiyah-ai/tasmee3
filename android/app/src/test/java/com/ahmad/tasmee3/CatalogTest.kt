package com.ahmad.tasmee3

import org.junit.Assert.assertEquals
import org.junit.Test

class CatalogTest {
    /** The value admin.js gives for the same text: if these differ, the apps refuse what was published. */
    @Test fun hashMatchesThePanel() = assertEquals("84f30df6451b4e215adbd49d7aff6c3b", Catalog.hash("اَللّهُمَّ إِنِّي\nأَسْأَلُكَ"))
}
