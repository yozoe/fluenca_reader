# Local book fixtures

This directory is for local smoke-test books. Binary books are intentionally ignored by Git and must not be redistributed.

The optional real-book tests currently recognize these filenames:

- `Jane+Eyre.pdf`
- `Harry Potter and the Goblet of - J.K. Rowling.epub`
- `pg3090-images-3.epub` (Project Gutenberg #3090, Maupassant's short stories)
- `pg3090-images.mobi` (the MOBI edition of the same book)
- `Call+Me+by+Your+Name.mobi`

If a fixture is absent, its corresponding test is skipped.
