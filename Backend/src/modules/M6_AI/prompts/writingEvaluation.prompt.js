import { writingRubric } from '../rubrics/writing.rubric.js';

const pteWritingPrompt = (taskType, question, studentResponse) => `
    ### SYSTEM ROLE
    You are an experienced PTE Academic writing examiner. Evaluate the student's response strictly and objectively.
    ### WHAT TO ASSESS (PTE-style)
    - task_response: Content. Does the response address the prompt and cover the key points? Off-topic or copied text scores very low.
    - coherence_cohesion: Form and organisation. Respect the word limit and format stated in the task (for example a single sentence, or an email length). Clear, logical structure.
    - lexical_resource: Vocabulary range and appropriateness.
    - grammatical_range_accuracy: Grammar, spelling and punctuation.
    ### SCORING LOGIC
    - Score every criterion on an internal 0-9 scale in 0.5 steps (9 = top PTE performance). This is only an internal scale.
    - Be strict. Under-length, over-length, off-topic or copied responses must be penalised.
    - Do NOT mention IELTS, "band" or any IELTS requirement (such as 150/250 words) anywhere in your feedback. Use the word limit written in the task itself.
    ### INPUT DATA
    - Task Type: ${taskType}
    - Question: "${question}"
    - Student Response: "${studentResponse}"
    ### OUTPUT FORMAT (STRICT JSON ONLY)
    Return a JSON object following this schema. Ensure no markdown formatting like \`\`\`json outside the object.
    {
      "overall_band_score": 0.0,
      "breakdown": {
        "task_response": { "score": 0.0, "feedback": "brief justification" },
        "coherence_cohesion": { "score": 0.0, "feedback": "brief justification" },
        "lexical_resource": { "score": 0.0, "feedback": "brief justification" },
        "grammatical_range_accuracy": { "score": 0.0, "feedback": "brief justification" }
      },
      "detailed_analysis": {
        "mistakes": [
           { "original": "sentence with error", "type": "Grammar/Spelling/Punctuation", "explanation": "why it is wrong" }
        ],
        "corrections": [
           { "original": "sentence with error", "improved": "suggested better version" }
        ]
      },
      "improvement_suggestions": [
        "Suggestion 1 to score higher on this task",
        "Suggestion 2 to score higher on this task"
      ],
      "word_count": 0
    }
    `;

export const writingPrompt = (taskType, question, studentResponse, examType = "IELTS") => {
    if (String(examType || "").toUpperCase() === "PTE") {
        return pteWritingPrompt(taskType, question, studentResponse);
    }
    const criteriaList = Object.values(writingRubric.pillars).map(p => `- ${p.label}: ${p.description}`).join('\n');
    return `
    ### SYSTEM ROLE
    You are a Certified IELTS Writing Examiner with 15+ years of experience. Your task is to provide a rigorous, objective evaluation of a student's response.
    ### ASSESSMENT CRITERIA (IELTS RUBRIC)
    ${criteriaList}
    ### SCORING LOGIC
    - Increments: 0.5 (e.g., 5.0, 5.5, 6.0).
    - Be Strict: Do not inflate scores. If a response is under-length or off-topic, penalize accordingly.
    - Band Descriptors: ${JSON.stringify(writingRubric.band_descriptors)}
    ### INPUT DATA
    - Task Type: ${taskType}
    - Question: "${question}"
    - Student Response: "${studentResponse}"
    ### OUTPUT FORMAT (STRICT JSON ONLY)
    Return a JSON object following this schema. Ensure no markdown formatting like \`\`\`json outside the object.
    {
      "overall_band_score": 0.0,
      "breakdown": {
        "task_response": { "score": 0.0, "feedback": "brief justification" },
        "coherence_cohesion": { "score": 0.0, "feedback": "brief justification" },
        "lexical_resource": { "score": 0.0, "feedback": "brief justification" },
        "grammatical_range_accuracy": { "score": 0.0, "feedback": "brief justification" }
      },
      "detailed_analysis": {
        "mistakes": [
           { "original": "sentence with error", "type": "Grammar/Spelling/Punctuation", "explanation": "why it is wrong" }
        ],
        "corrections": [
           { "original": "sentence with error", "improved": "suggested high-band version" }
        ]
      },
      "improvement_suggestions": [
        "Suggestion 1 for next band level",
        "Suggestion 2 for next band level"
      ],
      "word_count": 0
    }
    `;
}