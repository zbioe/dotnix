use codex_mermaid::{RenderError, render_preview, render_spans};

fn main() {
    let graph = r##"flowchart TB
        subgraph PROD["Infraestrutura existente"]
            VM1["VM Edge<br/>NGINX + PM2"]
            VM2["VM Aplicações<br/>Docker"]
        end
        VM1 & VM2 --> COR["Coroot"]
        COR <--> PROM["Prometheus"]
        style COR fill:#166534,color:#fff"##;
    let flat = r#"flowchart TB
        VM1["VM Edge<br/>NGINX + PM2"]
        VM2["VM Aplicações<br/>Docker"]
        VM1 & VM2 --> COR["Coroot"]
        COR <--> PROM["Prometheus"]"#;
    assert_eq!(render_preview(graph, 120).unwrap(), render_spans(flat, 120).unwrap());
    let icons = "graph TD\nA[☁️ DNS] -.-> B[API]\nstyle B fill:#166534,color:#fff";
    assert_eq!(render_preview(icons, 80).unwrap(), render_spans("graph TD\nA[☁ DNS] -.-> B[API]", 80).unwrap());
    for source in [flat, "sequenceDiagram\nA->>B: Hello", "graph TD\nsubgraph X\nA --> B",
                   "graph TD\nA --> B\nend", "graph TD\nA[bad\x1b]"] {
        assert_eq!(render_preview(source, 120), render_spans(source, 120));
    }
    assert_eq!(render_preview(graph, 2), Err(RenderError::TooWide));
    assert_eq!(render_preview(&"a".repeat(17000), 80), Err(RenderError::Limit));
}
