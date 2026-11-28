/** 法律条款 Markdown 的极简块级解析（只支持标题/段落/列表，够 rawfile 正文用）。 */
export type LegalBlockType = 'h1' | 'h2' | 'p' | 'li';

export interface LegalBlock {
  type: LegalBlockType;
  text: string;
}

export class LegalMarkdown {
  static parse(md: string): LegalBlock[] {
    const lines: string[] = md.split('\n');
    const blocks: LegalBlock[] = [];
    for (let i = 0; i < lines.length; i++) {
      const raw: string = lines[i].replace(/\r/g, '');
      const line: string = raw.trim();
      if (line.length === 0) continue;
      if (line.startsWith('### ')) {
        blocks.push({ type: 'h2', text: line.substring(4).trim() });
      } else if (line.startsWith('## ')) {
        blocks.push({ type: 'h2', text: line.substring(3).trim() });
      } else if (line.startsWith('# ')) {
        blocks.push({ type: 'h1', text: line.substring(2).trim() });
      } else if (line.startsWith('- ') || line.startsWith('* ')) {
        blocks.push({ type: 'li', text: line.substring(2).trim() });
      } else if (/^\d+[.、]\s?/.test(line)) {
        blocks.push({ type: 'li', text: line });
      } else {
        blocks.push({ type: 'p', text: line });
      }
    }
    return blocks;
  }

  /** 首屏摘要：取第一段正文，供设置页「隐私政策」行做副标题 */
  static summary(md: string, maxLen: number): string {
    const blocks = LegalMarkdown.parse(md);
    for (const b of blocks) {
      if (b.type === 'p') {
        return b.text.length > maxLen ? `${b.text.substring(0, maxLen)}…` : b.text;
      }
    }
    return '';
  }
}
