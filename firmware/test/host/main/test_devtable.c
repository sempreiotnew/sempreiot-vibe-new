/* DEVICE_TABLE pages (protocol §7.12): format 2 (v3.8) stays byte for byte
 * what it was, format 3 (v3.17) appends CAPS u16 after LINK and sets COUNT
 * bit 5 (with bits 6 and 7), and the page that holds a unit is found in the
 * format the tablet asked. siot_coordinator's encoder (coord_devtable.c). */
#include <string.h>

#include "unity.h"

#include "coord_internal.h"
#include "siot_safr.h"

static siot_devtab_entry_t entry(uint8_t last, const char *name, uint16_t caps)
{
    siot_devtab_entry_t e;
    memset(&e, 0, sizeof(e));
    const uint8_t mac[6] = { 0x24, 0x6F, 0x28, 0x00, 0x00, last };
    memcpy(e.mac, mac, 6);
    e.role = SAFR_ROLE_NODE;
    e.state = 1; /* online */
    e.flags = 0x01 | 0x20; /* SEEN_EVER | PENDING_LIMITS */
    e.last_seen_ms = 9000;
    strcpy(e.name, name);
    e.product = 0x02FF;
    e.hw_rev = 1;
    strcpy(e.fw, "0.9.0");
    e.zone_id = 0x0003;
    e.address_id = 0x0004;
    e.link = SAFR_DT_LINK_MESH;
    e.caps = caps;
    return e;
}

TEST_CASE("devtable: format 2 entry unchanged, format 3 appends CAPS", "[devtable]")
{
    siot_devtab_entry_t es[1] = { entry(0x0A, "Sala", SAFR_CAP_TEMPERATURE | SAFR_CAP_HUMIDITY) };
    uint8_t p2[SAFR_MAX_PAYLOAD], p3[SAFR_MAX_PAYLOAD];
    uint8_t pages = 0;

    const size_t n2 = coord_devtable_encode_page(es, 1, 10000, 1, 2, &pages, p2);
    TEST_ASSERT_EQUAL(1, pages);
    /* header 5 + MAC 6, ROLE, STATE, FLAGS, AGE 2, NAME_LEN + 4, ZONE_LEN
     * + PRODUCT 2, HW_REV, FW_LEN + 5 + ZONE_ID 2, ADDRESS_ID 2, LINK */
    static const uint8_t want2[] = {
        1, 1, 0, 1, 0x80 | 0x40 | 1,
        0x24, 0x6F, 0x28, 0x00, 0x00, 0x0A, SAFR_ROLE_NODE, 1, 0x21, 0x00, 0x01,
        4, 'S', 'a', 'l', 'a', 0,
        0x02, 0xFF, 1, 5, '0', '.', '9', '.', '0',
        0x00, 0x03, 0x00, 0x04, SAFR_DT_LINK_MESH,
    };
    TEST_ASSERT_EQUAL(sizeof(want2), n2);
    TEST_ASSERT_EQUAL_HEX8_ARRAY(want2, p2, sizeof(want2));

    const size_t n3 = coord_devtable_encode_page(es, 1, 10000, 1, 3, &pages, p3);
    TEST_ASSERT_EQUAL(1, pages);
    TEST_ASSERT_EQUAL(n2 + 2, n3);
    TEST_ASSERT_EQUAL_HEX8(0x80 | 0x40 | 0x20 | 1, p3[4]); /* bit 5 implies 6 and 7 */
    TEST_ASSERT_EQUAL_HEX8_ARRAY(&p2[5], &p3[5], n2 - 5);   /* the same entry ... */
    TEST_ASSERT_EQUAL_HEX8(0x00, p3[n2]);                   /* ... then CAPS u16 */
    TEST_ASSERT_EQUAL_HEX8(SAFR_CAP_TEMPERATURE | SAFR_CAP_HUMIDITY, p3[n2 + 1]);

    /* formats 0 and 1 do not carry it either */
    TEST_ASSERT_EQUAL(n2 - 5, coord_devtable_encode_page(es, 1, 10000, 1, 1, NULL, p2));
    TEST_ASSERT_EQUAL_HEX8(0x80 | 1, p2[4]);
    TEST_ASSERT_EQUAL(n2 - 5 - 4 - 5, coord_devtable_encode_page(es, 1, 10000, 1, 0, NULL, p2));
    TEST_ASSERT_EQUAL_HEX8(1, p2[4]);
}

TEST_CASE("devtable: format 3 pages fit and the page of a unit is found", "[devtable]")
{
    static siot_devtab_entry_t es[40];
    char name[SIOT_NAME_MAX_LEN + 1];
    memset(name, 'n', SIOT_NAME_MAX_LEN);
    name[SIOT_NAME_MAX_LEN] = '\0';
    for (int i = 0; i < 40; i++) es[i] = entry((uint8_t)i, i % 2 ? name : "x", SAFR_CAP_TEMPERATURE);

    for (uint8_t fmt = 0; fmt <= 3; fmt++) {
        uint8_t p[SAFR_MAX_PAYLOAD];
        uint8_t pages = 0;
        coord_devtable_encode_page(es, 40, 10000, 1, fmt, &pages, p);
        size_t seen = 0;
        for (uint8_t pg = 1; pg <= pages; pg++) {
            const size_t n = coord_devtable_encode_page(es, 40, 10000, pg, fmt, NULL, p);
            TEST_ASSERT_TRUE(n > 0 && n <= SAFR_MAX_PAYLOAD);
            const uint8_t m = fmt >= 3 ? (p[4] & 0x1F) : (p[4] & 0x3F);
            TEST_ASSERT_TRUE(m <= 31);
            /* every unit of this page says this page */
            for (size_t k = 0; k < m; k++) {
                TEST_ASSERT_EQUAL(pg, coord_devtable_page_of(es, 40, fmt, seen + k));
            }
            seen += m;
        }
        TEST_ASSERT_EQUAL(40, seen);
        TEST_ASSERT_EQUAL(0, coord_devtable_page_of(es, 40, fmt, 40)); /* past the end */
    }
}
