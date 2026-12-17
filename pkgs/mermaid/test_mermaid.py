import unittest

from mermaid import extract


class Mermaid(unittest.TestCase):
    def test_codex(self):
        source = """  graph TD
      U["👤 Usuário<br/>São Paulo · Chrome"]
      F["🌐 Frontend<br/>LCP 1,2s · 32 usuários"]

      U -.-> F

      style F fill:#166534,color:#fff

  Valores ilustrativos."""
        diagram = extract("graph LR\n  old --> graph\n" + source, pane=True)
        self.assertTrue(diagram.startswith("graph TD"))
        self.assertIn("Usuário<br/>São Paulo", diagram)
        self.assertIn("U -.-> F", diagram)
        self.assertTrue(diagram.endswith("color:#fff"))

    def test_markdown(self):
        text = "before\n```mermaid\nsequenceDiagram\nA->>B: hi\n```\nafter"
        self.assertEqual(extract(text), "sequenceDiagram\nA->>B: hi")

    def test_missing(self):
        with self.assertRaises(ValueError):
            extract("ordinary terminal output", pane=True)
