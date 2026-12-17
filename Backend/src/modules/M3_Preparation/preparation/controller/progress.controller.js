import Joi from "joi";
import * as progressModel from "../model/progress.model.js";

const EXAMS = ["IELTS", "PTE"];
const SECTIONS = ["Reading", "Writing", "Listening", "Speaking"];

const examSchema = Joi.string().trim().uppercase().valid(...EXAMS).required();
const sectionSchema = Joi.string().trim().valid(...SECTIONS).required();

const querySchema = Joi.object({ exam: examSchema });
const toggleSchema = Joi.object({
    exam: examSchema,
    section: sectionSchema,
    lesson_key: Joi.string().trim().min(1).max(300).required(),
    completed: Joi.boolean().required(),
});
const bookmarkSchema = Joi.object({
    exam: examSchema,
    section: sectionSchema,
    lesson_key: Joi.string().trim().min(1).max(300).required(),
    saved: Joi.boolean().required(),
});
const visitSchema = Joi.object({ exam: examSchema, section: sectionSchema });

const fail = (res, error) => {
    console.error(error);
    return res.status(500).json({ success: false, message: "Internal server error" });
};

const badRequest = (res, error) =>
    res.status(400).json({ success: false, message: error.details[0].message });

export const getMyProgress = async (req, res) => {
    try {
        const { error, value } = querySchema.validate(req.query, { stripUnknown: true });
        if (error) return badRequest(res, error);
        const data = await progressModel.getProgress({ userId: req.user.id, exam: value.exam });
        return res.status(200).json({ success: true, data });
    } catch (err) {
        return fail(res, err);
    }
};

export const setLessonProgress = async (req, res) => {
    try {
        const { error, value } = toggleSchema.validate(req.body, { stripUnknown: true });
        if (error) return badRequest(res, error);
        await progressModel.setLessonCompleted({
            userId: req.user.id,
            exam: value.exam,
            section: value.section,
            lessonKey: value.lesson_key,
            completed: value.completed,
        });
        await progressModel.recordVisit({ userId: req.user.id, exam: value.exam, section: value.section });
        return res.status(200).json({ success: true });
    } catch (err) {
        return fail(res, err);
    }
};

export const recordSectionVisit = async (req, res) => {
    try {
        const { error, value } = visitSchema.validate(req.body, { stripUnknown: true });
        if (error) return badRequest(res, error);
        await progressModel.recordVisit({ userId: req.user.id, exam: value.exam, section: value.section });
        return res.status(200).json({ success: true });
    } catch (err) {
        return fail(res, err);
    }
};

export const getMyBookmarks = async (req, res) => {
    try {
        const { error, value } = querySchema.validate(req.query, { stripUnknown: true });
        if (error) return badRequest(res, error);
        const data = await progressModel.getBookmarks({ userId: req.user.id, exam: value.exam });
        return res.status(200).json({ success: true, data });
    } catch (err) {
        return fail(res, err);
    }
};

export const setLessonBookmark = async (req, res) => {
    try {
        const { error, value } = bookmarkSchema.validate(req.body, { stripUnknown: true });
        if (error) return badRequest(res, error);
        await progressModel.setBookmark({
            userId: req.user.id,
            exam: value.exam,
            section: value.section,
            lessonKey: value.lesson_key,
            saved: value.saved,
        });
        return res.status(200).json({ success: true });
    } catch (err) {
        return fail(res, err);
    }
};
