#pragma once

#include <QString>

class QTextDocument;

// Writes a QTextDocument back to GitHub-flavoured markdown, close to how a person types it:
// no re-wrapping of paragraphs, tidy lists, tables and fenced code. (Qt's own writer wraps
// paragraphs at 80 columns and treats every run as `code` when the editor font is monospaced.)
QString toMarkdown(const QTextDocument *doc);
