# What this reranker does not provide

The command consumes already-computed INT8 embedding rows. It neither
converts text to embeddings nor generates tokens. It selects four
candidate IDs and exact integer scores, not probabilities or language
model logits.

| Component | What exists in InsiLang separately | What is not provided by InsiRank |
| --- | --- | --- |
| Tokenizer | The [legacy Llama example](../../../stdlib/llm/llama.md) accepts token IDs and delegates tokenization to a matching external tokenizer. | No raw text input, vocabulary, Unicode normalization, model-specific tokenization or special-token policy. |
| Model format and loading | The [Transformer example](../../../stdlib/llm/README.md#checkpoint-layout) documents ILM1 and mixed BF16 ILB1. Legacy FP32 Llama has a separate supported checkpoint path. | IRK1 contains raw embedding rows plus requests, not a generative checkpoint. It has no general GGUF, safetensors, or ONNX importer, transformer layer schema, allocator for model weights, or conversion pipeline. |
| Sustained inference | The [legacy Llama path](../../../stdlib/llm/llama.md) caches keys/values. The separate documented [Transformer decoder](../../../stdlib/llm/README.md#computation-and-memory) recomputes the prefix on generation. | No prefill, decode loop, KV cache, token streaming, persistent request scheduler, cancellation, or measured cold/warm tokens per second. Repeating a fixed embedding request is not sustained generation. |

For a future experiment, select one licensed model, fix its tokenizer
and format version, compare token IDs and output against an independent
reference, and only then measure end-to-end generation. Keep first-token
latency, steady tokens/s and memory at representative context lengths
separate. The current work does not load model artifacts or connect to
adaBrain or Synara traffic.
