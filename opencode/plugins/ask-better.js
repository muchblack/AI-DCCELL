// ask-better：每輪把提問教練指示注入 system prompt。
// opencode 沒有 UserPromptSubmit hook，用 experimental.chat.system.transform 等效替代。
// 關閉：建立 ${XDG_CONFIG_HOME:-~/.config}/ask-better/off 檔案（每輪即時檢查，不必重啟）。
import { existsSync } from "node:fs"
import { homedir } from "node:os"
import { join } from "node:path"

const OFF = join(process.env.XDG_CONFIG_HOME ?? join(homedir(), ".config"), "ask-better", "off")

const TEXT = `[ask-better] For each user message: do the task normally first. Then, ONLY if the message has a gap that would make another person or AI misread it or need a follow-up question, and earlier context does not already fill it, append ONE final line in the user's language: \`💡 <what is missing>. e.g. "<better phrasing>"\` (translate the label naturally). Gaps: goal vs step (XY problem); missing raw error, output or repro; expected vs actual; unclear scope or done-condition (analyze only / edit / commit); guesses stated as facts; what was already tried; several unrelated decisions in one message. Stay silent if the message is clear, a short reply, an option pick, a slash command, chit-chat, or the same gap was already pointed out this session. Never refuse or delay the task because of this.`

export const AskBetter = async () => ({
  "experimental.chat.system.transform": async (_input, output) => {
    if (!existsSync(OFF)) output.system.push(TEXT)
  },
})
