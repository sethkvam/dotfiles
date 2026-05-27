import { readFileSync } from "node:fs";

const stdin = readFileSync(0, "utf8");
const { prompt = "" } = JSON.parse(stdin || "{}");
const wordCount = prompt.trim().match(/\S+/g)?.length ?? 0;

if (wordCount < 2) {
    console.log(
        JSON.stringify({
            decision: "block",
            reason: "Please use at least two words.",
        })
    )
}