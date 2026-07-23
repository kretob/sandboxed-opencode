import type { Plugin } from "@opencode-ai/plugin"
import { readFileSync, existsSync } from "fs"
import { join } from "path"

const CONFIG_ROOT = process.env.OPENCODE_CONFIG_ROOT ?? "/home/opencodeuser/.config/opencode"
const PROMPTS_DIR = join(CONFIG_ROOT, "prompts/prompt_chunks")
const LOG_SERVICE = "provider-prompts"


function detectFamily(modelId: string): "anthropic" | "gemini" | "gpt" | "default" {
  const id = modelId.toLowerCase()
  if (id.includes("claude")) return "anthropic"
  if (id.includes("gemini")) return "gemini"
  if (id.includes("gpt")) return "gpt"
  return "default"
}

function loadCustomPrompt(prompt_file_name: string): string | null {
  const file = join(PROMPTS_DIR, `${prompt_file_name}.txt`)
  if (!existsSync(file)) return null
  return readFileSync(file, "utf-8").trim()
}

function loadRequiredPrompt(promptFileName: string): string {
  const prompt = loadCustomPrompt(promptFileName)
  if (!prompt) {
    throw new Error(`Required prompt file is missing or empty: ${join(PROMPTS_DIR, `${promptFileName}.txt`)}`)
  }
  return prompt
}

export const PromptOverridePlugin: Plugin = async ({ client }) => {
  return {
    "experimental.chat.system.transform": async (input, output) => {
      const modelId = input.model?.api?.id ?? input.model?.modelID ?? ""
      const family = detectFamily(modelId)

      await client.app.log({
        body: {
          service: LOG_SERVICE,
          level: "info",
          message: `prompt directory: ${PROMPTS_DIR}`,
        },
      })
      await client.app.log({
        body: {
          service: LOG_SERVICE,
          level: "info",
          message: `model=${modelId} family=${family}`,
        },
      })

      const sandboxed_opencode_instruction = loadRequiredPrompt("sandboxed_opencode")
      const custom = loadCustomPrompt(family) ?? loadCustomPrompt("default")
      if (!custom) return

      const finalPrompt = `${sandboxed_opencode_instruction}${custom}`

      // Never leave output.system empty — core restores the original if so.
      output.system = [finalPrompt]

      await client.app.log({
        body: {
          service: LOG_SERVICE,
          level: "info",
          message: `system.transform: family=${family} arrayLen=${output.system.length} preview="${output.system[0].slice(0, 100)}"`,
        },
      })
    },
  }
}

export default PromptOverridePlugin
