import os, sys, unittest
from datetime import datetime, timezone
sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "src"))
os.environ.setdefault("AWS_DEFAULT_REGION", "af-south-1")

import common, classification, registry, extraction, validation, review, search  # noqa: E402


class Authz(unittest.TestCase):
    def P(self, groups, tenant="t1", sub="u1"):
        return common.Principal({"sub": sub, "custom:tenant_id": tenant, "cognito:groups": groups})

    def test_group_parsing(self):
        self.assertEqual(common.parse_groups("[attorney reviewer]"), {"attorney", "reviewer"})
        self.assertEqual(common.parse_groups(["admin"]), {"admin"})

    def test_tenant_isolation(self):
        p = self.P(["admin"])
        self.assertFalse(common.can_see_document(p, {"tenant_id": "t2", "confidentiality": "STANDARD"}, None))

    def test_clearance(self):
        doc = {"tenant_id": "t1", "confidentiality": "PRIVILEGED", "case_id": "c"}
        case = {"tenant_id": "t1"}
        self.assertFalse(common.can_see_document(self.P(["paralegal"]), doc, case))
        self.assertTrue(common.can_see_document(self.P(["attorney"]), doc, case))

    def test_case_membership(self):
        case = {"tenant_id": "t1", "members": ["u9"]}
        self.assertFalse(common.can_see_case(self.P(["attorney"]), case))
        self.assertTrue(common.can_see_case(self.P(["records-manager"]), case))

    def test_missing_claims(self):
        with self.assertRaises(common.Forbidden):
            common.Principal({"sub": "x"})

    def test_separation_of_duties(self):
        with self.assertRaises(common.Forbidden):
            review.check_separation_of_duties({"uploaded_by": "u1"}, self.P(["reviewer"]))


class Logging(unittest.TestCase):
    def test_allow_list(self):
        with self.assertLogs("doculaw", level="INFO") as cm:
            common.log("x", document_id="d", text="SECRET", filename="a.pdf")
        self.assertIn('"document_id"', cm.output[0])
        self.assertNotIn("SECRET", cm.output[0])
        self.assertNotIn("a.pdf", cm.output[0])

    def test_safe_filename(self):
        self.assertEqual(common.safe_filename("../../etc/pass wd.pdf"), "pass_wd.pdf")


class Validation(unittest.TestCase):
    A = ["pdf", "png"]

    def test_ok(self):
        validation.check_header("pdf", b"%PDF-1.7", 100, self.A, 1000)

    def test_mismatch(self):
        with self.assertRaises(validation.ValidationRejected):
            validation.check_header("pdf", b"MZ\x90\x00", 100, self.A, 1000)

    def test_size_and_ext(self):
        with self.assertRaises(validation.ValidationRejected):
            validation.check_header("pdf", b"%PDF-", 5000, self.A, 1000)
        with self.assertRaises(validation.ValidationRejected):
            validation.check_header("exe", b"MZ", 10, self.A, 1000)

    def test_encrypted(self):
        self.assertTrue(validation.is_encrypted_pdf(b"trailer << /Encrypt 5 0 R >>"))


class Duplicates(unittest.TestCase):
    base = {"document_id": "new", "tenant_id": "t", "case_id": "c1", "sha256": "aa", "original_filename": "a.pdf"}

    def c(self, **kw):
        d = {"document_id": "old", "tenant_id": "t", "case_id": "c1", "sha256": "aa", "original_filename": "a.pdf",
             "processing_status": "COMPLETED", "version": 1}
        d.update(kw)
        return d

    def test_exact(self):
        self.assertEqual(registry.classify_duplicate(self.base, [self.c()])[0], "EXACT_DUPLICATE")

    def test_other_case_not_duplicate(self):
        self.assertEqual(registry.classify_duplicate(self.base, [self.c(case_id="c2")])[0], "NEW")

    def test_new_version(self):
        out = registry.classify_duplicate(self.base, [self.c(sha256="bb")])
        self.assertEqual(out, ("NEW_VERSION", "old", 2))

    def test_failed_ignored(self):
        self.assertEqual(registry.classify_duplicate(self.base, [self.c(processing_status="FAILED")])[0], "NEW")

    def test_self_ignored(self):
        self.assertEqual(registry.classify_duplicate(self.base, [self.c(document_id="new")])[0], "NEW")


class Classification(unittest.TestCase):
    NDA = "MUTUAL NON-DISCLOSURE AGREEMENT. Effective Date: 1 March 2025. The Disclosing Party and the Receiving Party agree that Confidential Information shall..."

    def test_nda(self):
        top = classification.score_types(self.NDA)[0]
        self.assertEqual(top[0], "NDA")
        self.assertEqual(top[1], 1.0)

    def test_unknown(self):
        self.assertEqual(classification.score_types("lorem ipsum")[0][1], 0.0)

    def test_fields_and_dates(self):
        f = classification.extract_fields(self.NDA, "NDA")
        self.assertIn("effective_date", f)
        self.assertIsNotNone(classification.parse_date("1 March 2025"))
        self.assertIsNone(classification.parse_date("garbage"))

    def test_review_reasons(self):
        cls = {"document_type": "NDA", "confidence": 0.5, "margin": 0.5}
        r = classification.decide_review(cls, {"avg_confidence": 99}, {}, {"confidentiality": "STANDARD"},
                                         {"status": "OPEN"}, 0.8, 0.85)
        self.assertEqual(r, ["LOW_CLASSIFICATION_CONFIDENCE", "MISSING_REQUIRED_FIELDS"])

    def test_clean_pass(self):
        cls = {"document_type": "NDA", "confidence": 1.0, "margin": 0.6}
        r = classification.decide_review(cls, {"avg_confidence": 97}, {"effective_date": "1 March 2025"},
                                         {"confidentiality": "STANDARD"}, {"status": "OPEN"}, 0.8, 0.85,
                                         now=datetime(2026, 1, 1, tzinfo=timezone.utc))
        self.assertEqual(r, [])

    def test_privilege_and_case(self):
        cls = {"document_type": "NDA", "confidence": 1.0, "margin": 0.6, "privilege_suspected": True}
        r = classification.decide_review(cls, {"avg_confidence": 99}, {"effective_date": "1 March 2025"},
                                         {"confidentiality": "STANDARD"}, None, 0.8, 0.85)
        self.assertEqual(r, ["CASE_NOT_FOUND", "PRIVILEGE_SUSPECTED"])


class Textract(unittest.TestCase):
    def test_parse(self):
        blocks = [{"Id": "1", "BlockType": "LINE", "Text": "Hello", "Page": 1, "Confidence": 99.0},
                  {"Id": "2", "BlockType": "LINE", "Text": "World", "Page": 1, "Confidence": 50.0},
                  {"Id": "3", "BlockType": "TABLE", "Page": 1}]
        p = extraction.parse_blocks(blocks)
        self.assertEqual(p["pages"][0]["lines"], ["Hello", "World"])
        self.assertEqual(p["tables"], 1)
        self.assertEqual(p["low_confidence_ratio"], 0.5)


class Search(unittest.TestCase):
    def test_query_always_filters(self):
        p = common.Principal({"sub": "u", "custom:tenant_id": "t1", "cognito:groups": ["paralegal"]})
        q = search.build_query(p, {"document_type": "NDA"}, ["c1"], "indemnity")
        f = q["bool"]["filter"]
        self.assertIn({"term": {"tenant_id": "t1"}}, f)
        self.assertIn({"range": {"confidentiality_level": {"lte": 1}}}, f)
        self.assertIn({"terms": {"case_id": ["c1"]}}, f)

    def test_corrections_validation(self):
        with self.assertRaises(common.BadRequest):
            review.build_corrections({"document_type": "BOGUS"}, {"NDA"})
        self.assertEqual(review.build_corrections({"document_type": "NDA"}, {"NDA"}), {"document_type": "NDA"})


if __name__ == "__main__":
    unittest.main()
