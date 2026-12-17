import pool from "../../../config/db.js";
import { isGeneralTopicTag } from "../../../utils/topicTag.js";
import { sendNotification, sendBulkNotifications } from "../services/notification.service.js";
import { emitPostRemovedFromFeed } from "../socketIO/event.engine.js";
import { isNotificationSuppressed } from "../../M7_Community/models/control.model.js";

export const handlePostCreatedNotification = async (io, post) => {
    const { topic_tag, user_id: authorId, id: postId, title: postTitle } = post;
    if (!topic_tag || isGeneralTopicTag(topic_tag)) return;

    const track = String(topic_tag).trim().toUpperCase();
    if (track !== "IELTS" && track !== "PTE") return;

    // Match users whose preference OR paid unlock includes this track
    const result = await pool.query(
        `SELECT id FROM users
         WHERE id != $1
           AND role != 'admin'
           AND (
             UPPER(COALESCE(preference, '')) = $2
             OR UPPER(COALESCE(unlocked_exam, '')) = $2
             OR UPPER(COALESCE(unlocked_exam, '')) = 'BOTH'
             OR LOWER(COALESCE(subscription, 'free')) = 'premium'
           )`,
        [authorId, track]
    );

    const recipientIds = result.rows.map((row) => row.id);
    if (!recipientIds.length) return;

    return sendBulkNotifications({
        io,
        recipientIds,
        senderId: authorId,
        type: "preference_new_post",
        title: `New ${track} community post`,
        message: `Someone shared “${postTitle}” in ${track}. Tap to join the discussion.`,
        postId,
    });
};

// req.user comes from the JWT and has no full_name, so the actor name is read from the DB.
const resolveActorName = async (actorId, fallback = "") => {
    if (fallback && String(fallback).trim()) return String(fallback).trim();
    if (!actorId) return "Someone";
    try {
        const { rows } = await pool.query(`SELECT full_name FROM users WHERE id = $1`, [actorId]);
        const name = rows[0]?.full_name;
        return name && String(name).trim() ? String(name).trim() : "Someone";
    } catch (err) {
        console.error("[Notification] actor name lookup failed:", err.message);
        return "Someone";
    }
};

// A muted post or a blocked user must not produce notifications. Fails open on DB errors.
const isSuppressed = async (params) => {
    try {
        return await isNotificationSuppressed(params);
    } catch (err) {
        console.error("[Notification] suppression check failed:", err.message);
        return false;
    }
};

export const handleLikeNotification = async (io, { actorId, actorName, postOwnerId, postId }) => {
    if (actorId === postOwnerId) return;
    if (await isSuppressed({ recipientId: postOwnerId, actorId, postId })) return;
    const name = await resolveActorName(actorId, actorName);
    // One grouped notification per post: "Ali liked your post" -> "Ali and 3 others liked your post".
    let others = 0;
    try {
        const { rows } = await pool.query(
            `SELECT COUNT(*)::INT AS total FROM post_likes WHERE post_id = $1 AND user_id <> $2`,
            [postId, postOwnerId]
        );
        others = Math.max((rows[0]?.total || 1) - 1, 0);
    } catch (err) {
        console.error("[Notification] like count lookup failed:", err.message);
    }
    const message = others > 0
        ? `${name} and ${others} ${others === 1 ? "other" : "others"} liked your post.`
        : `${name} liked your post.`;
    return sendNotification({
        io,
        recipientId: postOwnerId,
        senderId: actorId,
        type: "post_like",
        title: "New Like",
        message,
        postId,
        replaceExisting: true,
    });
};

export const handleCommentNotification = async (io, { actorId, actorName, postOwnerId, postId }) => {
    if (actorId === postOwnerId) return;
    if (await isSuppressed({ recipientId: postOwnerId, actorId, postId })) return;
    const name = await resolveActorName(actorId, actorName);
    return sendNotification({
        io,
        recipientId: postOwnerId,
        senderId: actorId,
        type: "post_comment",
        title: "New Comment",
        message: `${name} commented on your post.`,
        postId,
    });
};

export const handleReplyNotification = async (io, { actorId, actorName, parentCommentOwnerId, postId, commentId }) => {
    if (actorId === parentCommentOwnerId) return;
    if (await isSuppressed({ recipientId: parentCommentOwnerId, actorId, postId })) return;
    const name = await resolveActorName(actorId, actorName);
    return sendNotification({
        io,
        recipientId: parentCommentOwnerId,
        senderId: actorId,
        type: "comment_reply",
        title: "New Reply",
        message: `${name} replied to your comment.`,
        postId,
        commentId,
    });
};

export const handleModerationNotification = async (io, { postId, postOwnerId, action, adminFeedback }) => {
    let dbNotificationType;
    let title;
    if (action === "delete") {
        dbNotificationType = "post_deleted";
        title = "Post Deleted";
        emitPostRemovedFromFeed(io, postId);
    } else if (action === "unflag") {
        dbNotificationType = "post_unflagged";
        title = "Post Restored";
    } else {
        dbNotificationType = "post_flagged";
        title = "Post Flagged";
    }

    const ACTION_PAST = { delete: "deleted", flag: "flagged", unflag: "restored" };
    const message = adminFeedback || `Your post was ${ACTION_PAST[action] || "reviewed"} by an admin${action === "unflag" ? "." : " for violating community guidelines."}`;

    return sendNotification({
        io,
        recipientId: postOwnerId,
        type: dbNotificationType,
        title,
        message,
        postId,
    });
};

// Admins are told when a user reports a post (reuses the admin_new_post type, no new enum value).
export const handleAdminPostReportedNotification = async (io, { post, reporterId, reason, flagged }) => {
    const result = await pool.query(`SELECT id FROM users WHERE role = 'admin'`);
    const adminIds = result.rows.map((row) => row.id);
    if (!adminIds.length) return;
    const detail = reason?.trim() ? ` Reason: ${reason.trim().slice(0, 120)}` : "";
    return sendBulkNotifications({
        io,
        recipientIds: adminIds,
        senderId: reporterId,
        type: "admin_new_post",
        title: flagged ? "Post reported and hidden" : "Post reported by a user",
        message: `"${post.title || "Untitled"}" was reported.${detail}`,
        postId: post.id,
    });
};

export const handleAdminNewUserNotification = async (io, newUser) => {
    const result = await pool.query(`SELECT id FROM users WHERE role = 'admin'`);
    const adminIds = result.rows.map((row) => row.id);
    if (!adminIds.length) return;
    return sendBulkNotifications({
        io,
        recipientIds: adminIds,
        type: "admin_new_user",
        title: "New student registered",
        message: `${newUser.full_name} (${newUser.email}) just joined Testiva.`,
        senderId: newUser.id,
    });
};

export const handleAdminNewPostNotification = async (io, newPost) => {
    const result = await pool.query(`SELECT id FROM users WHERE role = 'admin'`);
    const adminIds = result.rows.map((row) => row.id);
    if (!adminIds.length) return;
    return sendBulkNotifications({
        io,
        recipientIds: adminIds,
        type: "admin_new_post",
        title: "New community post to review",
        message: `New post in ${newPost.topic_tag}: “${newPost.title || "Untitled"}”.`,
        postId: newPost.id,
        senderId: newPost.user_id,
    });
};

export const handleAdminPreferenceChangeNotification = async (io, { user, targetPreference, feedback }) => {
    const result = await pool.query(`SELECT id FROM users WHERE role = 'admin'`);
    const adminIds = result.rows.map((row) => row.id);
    if (!adminIds.length) return;
    const summary = feedback?.trim() ? `: ${feedback.trim().slice(0, 120)}` : "";
    return sendBulkNotifications({
        io,
        recipientIds: adminIds,
        senderId: user.id,
        type: "preference_change_request",
        title: "Preference change request",
        message: `${user.full_name} asked to switch from ${user.preference || "none"} → ${targetPreference}${summary}`,
    });
};

export const handleAdminSubscriptionNotification = async (io, payload) => {
    const result = await pool.query(`SELECT id FROM users WHERE role = 'admin'`);
    const adminIds = result.rows.map((row) => row.id);
    if (!adminIds.length) return;
    return sendBulkNotifications({
        io,
        recipientIds: adminIds,
        type: "admin_subscription_changed",
        title: "Manual Subscription Update",
        message: `${payload.full_name}'s subscription was manually changed from ${payload.old_sub} to ${payload.new_sub}.`,
        senderId: payload.user_id,
    });
};

export const handleTestResultSyncedNotification = async (io, { userId, attemptId, testTitle }) => {
    if (!userId) return;
    return sendNotification({
        io,
        recipientId: userId,
        type: "test_result_synced",
        title: "Test Result Uploaded",
        message: `Your "${testTitle || "mock test"}" result has been uploaded and evaluated. Tap to view in All Tests.`,
        postId: attemptId,
    });
};
