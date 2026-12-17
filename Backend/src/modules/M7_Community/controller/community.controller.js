import * as PostModel from '../models/post.model.js';
import * as CommentModel from '../models/comment.model.js';
import * as LikeModel from '../models/like.model.js';
import * as ShareModel from '../models/share.model.js';
import * as FlagModel from '../models/flag.model.js';
import * as ControlModel from '../models/control.model.js';
import { validateCreatePost, validateUpdatePost, validatePostId, validateGetPosts, validateSharePost, validateCreateComment, validateUpdateComment, validateCommentId, validateAdminFlagPost, validateAdminDeletePost, validateUserIdParam, validateReportPost } from '../validator/community.validator.js';
import { getOnlineCount } from '../../M6_AI/services/presence.service.js';
// AI moderation runs on student create/update only (moderatePost / moderateComment).
// Admin flag/unflag/delete below is human moderation — does not call Gemini.
// Preview API (unused by Admin UI): POST /api/v1/ai/moderate/preview
import { moderatePost, moderateComment } from '../../M6_AI/services/moderation.service.js';
import { sendPostFlaggedEmail } from '../../../email_templates/email.service.js';
import { DEFAULT_MODERATION_REASON } from '../../../utils/email.moderation.js';
import { emitPostCreated, emitPostLiked, emitCommentCreated, emitCommentLiked, emitPostFlagged, emitPostRemovedFromFeed } from '../../M9_Notification/socketIO/event.engine.js';
import { handlePostCreatedNotification, handleLikeNotification, handleCommentNotification, handleReplyNotification, handleModerationNotification, handleAdminNewPostNotification, handleAdminPostReportedNotification } from '../../M9_Notification/engine/notification.engine.js';
import { sendError, buildPagination } from '../../../utils/helpers.js';
import { processAndUploadPostImage } from '../../M1_Identity/user/services/image.service.js';

const USER_PAGE_LIMIT = 10;
const ADMIN_PAGE_LIMIT = 8;
const MAX_PINNED_POSTS = 3;
// Distinct reports needed before a post is hidden from the feed and sent to the flagged queue.
// Anti-spam for new posts (students only; admins are exempt).
const POST_LIMIT_PER_MINUTE = Math.max(Number.parseInt(process.env.POST_LIMIT_PER_MINUTE, 10) || 3, 1);
const DUPLICATE_POST_WINDOW_MIN = Math.max(Number.parseInt(process.env.DUPLICATE_POST_WINDOW_MIN, 10) || 10, 1);
const REPORT_FLAG_THRESHOLD = Math.max(Number.parseInt(process.env.REPORT_FLAG_THRESHOLD, 10) || 1, 1);

const buildCommentTree = (comments, parentId = null) =>
  comments
    .filter((comment) => (comment.parent_id ?? null) === parentId)
    .map((comment) => ({
      ...comment,
      replies: buildCommentTree(comments, comment.id),
    }));

const buildFlagReason = (moderation) => {
  if (!moderation?.isFlagged) return null;
  const cats = Array.isArray(moderation.categories) && moderation.categories.length
    ? ` [${moderation.categories.join(', ')}]`
    : '';
  return `${moderation.reason || 'Flagged by AI moderation'}${cats}`;
};

export const createPost = async (req, res) => {
  try {
    const body = validateCreatePost(req.body);
    if (req.user.role !== 'admin') {
      const recent = await PostModel.countRecentPostsByUser({ userId: req.user.id, seconds: 60 });
      if (recent >= POST_LIMIT_PER_MINUTE) {
        res.set('Retry-After', '60');
        return res.status(429).json({
          success: false,
          message: 'You are posting too fast. Please wait a minute and try again.',
        });
      }
      const duplicate = await PostModel.hasDuplicatePost({
        userId: req.user.id,
        title: body.title,
        content: body.content,
        minutes: DUPLICATE_POST_WINDOW_MIN,
      });
      if (duplicate) {
        return res.status(409).json({
          success: false,
          message: 'You already posted the same thing recently.',
        });
      }
    }
    const moderation = await moderatePost({ title: body.title, content: body.content });
    const post = await PostModel.createPost({
      userId: req.user.id,
      topicTag: body.topic_tag,
      title: body.title,
      content: body.content,
      imageUrl: body.image_url || null,
      isFlagged: moderation.isFlagged,
      // This is a comment: Phase A — persist local|ai from moderation lane (admin still human-flags)
      flaggedBy: moderation.isFlagged ? (moderation.flaggedBy || 'local') : null,
      flagReason: buildFlagReason(moderation),
    });
    const fullPost = await PostModel.getPostById(post.id);

    if (moderation.isFlagged) {
      emitPostFlagged(req.io, req.user.id, {
        postId: post.id,
        reason: buildFlagReason(moderation),
        status: 'under_review',
      });
      handleAdminNewPostNotification(req.io, fullPost).catch(console.error);
      return res.status(201).json({
        success: true,
        data: { ...fullPost, status: 'under_review' },
        status: 'under_review',
        moderation: {
          is_flagged: true,
          status: 'under_review',
          message: 'Your post was submitted and is under review. It will appear in the community feed after approval.',
        },
      });
    }

    emitPostCreated(req.io, fullPost);
    handlePostCreatedNotification(req.io, fullPost).catch(console.error);
    handleAdminNewPostNotification(req.io, fullPost).catch(console.error);
    return res.status(201).json({
      success: true,
      data: { ...fullPost, status: 'published' },
      status: 'published',
    });
  } catch (err) { return sendError(res, err); }
};

// L5 — Cloudinary upload for community post images
export const uploadPostImage = async (req, res) => {
  try {
    if (!req.file?.buffer) {
      return res.status(400).json({ success: false, message: "Image file is required" });
    }
    const image_url = await processAndUploadPostImage(req.file.buffer);
    return res.status(200).json({ success: true, data: { image_url } });
  } catch (err) {
    console.error("uploadPostImage:", err);
    return res.status(400).json({
      success: false,
      message: err.message || "Image upload failed",
    });
  }
};

export const getPosts = async (req, res) => {
  try {
    const query = validateGetPosts(req.query);
    const page = Number(query.page || 1);
    const limit = USER_PAGE_LIMIT;
    const offset = (page - 1) * limit;
    // Shadow-flag: learners only see clean posts in the public feed
    const { posts, total } = await PostModel.getPostsPaginated({
      topicTag: query.topic_tag || 'All',
      filter: 'clean',
      search: query.search,
      limit, offset, userId: req.user.id, applyViewerFilters: true,
    });
    return res.json({ success: true, data: posts, meta: buildPagination({ page, limit, total }) });
  } catch (err) { return sendError(res, err); }
};

export const getPostDetail = async (req, res) => {
  try {
    const { postId } = validatePostId(req.params);
    const post = await PostModel.getPostById(postId);
    if (!post) return res.status(404).json({ success: false, message: 'Post not found' });
    if (post.is_flagged && post.user_id !== req.user.id && req.user.role !== 'admin') {
      return res.status(404).json({ success: false, message: 'Post not found' });
    }
    return res.json({ success: true, data: post });
  } catch (err) { return sendError(res, err); }
};

export const updatePost = async (req, res) => {
  try {
    const { postId } = validatePostId(req.params);
    const body = validateUpdatePost(req.body);
    const existing = await PostModel.getPostById(postId);
    if (!existing || existing.user_id !== req.user.id) {
      return res.status(404).json({ success: false, message: 'Post not found or unauthorized' });
    }
    const nextTitle = body.title ?? existing.title;
    const nextContent = body.content ?? existing.content;
    const moderation = await moderatePost({ title: nextTitle, content: nextContent });
    const updated = await PostModel.updatePost({
      postId,
      userId: req.user.id,
      title: body.title,
      content: body.content,
      isFlagged: moderation.isFlagged,
      flaggedBy: moderation.isFlagged ? (moderation.flaggedBy || 'local') : null,
      flagReason: buildFlagReason(moderation),
    });
    if (!updated) return res.status(404).json({ success: false, message: 'Post not found or unauthorized' });
    const fullPost = await PostModel.getPostById(postId);

    if (moderation.isFlagged) {
      emitPostRemovedFromFeed(req.io, postId);
      emitPostFlagged(req.io, req.user.id, {
        postId,
        reason: buildFlagReason(moderation),
        status: 'under_review',
      });
      return res.json({
        success: true,
        data: fullPost,
        moderation: {
          is_flagged: true,
          status: 'under_review',
          message: 'Your updated post is under review and hidden from the community feed.',
        },
      });
    }

    emitPostCreated(req.io, fullPost);
    return res.json({ success: true, data: fullPost });
  } catch (err) { return sendError(res, err); }
};

export const deletePost = async (req, res) => {
  try {
    const { postId } = validatePostId(req.params);
    const deleted = await PostModel.softDeletePost({ postId, userId: req.user.id });
    if (!deleted) return res.status(404).json({ success: false, message: 'Post not found or unauthorized' });
    return res.json({ success: true, message: 'Post deleted successfully' });
  } catch (err) { return sendError(res, err); }
};

export const togglePostLike = async (req, res) => {
  try {
    const { postId } = validatePostId(req.params);
    const result = await LikeModel.togglePostLike({ postId, userId: req.user.id });
    const likeCount = await LikeModel.getPostLikeCount(postId);
    const post = await PostModel.getPostById(postId);
    emitPostLiked(req.io, { postId, userId: req.user.id, topic_tag: post.topic_tag, likeCount });
    if (result.liked) {
      await handleLikeNotification(req.io, {
        actorId: req.user.id, postOwnerId: post.user_id, postId
      });
    }
    return res.json({ success: true, data: { ...result, like_count: likeCount } });
  } catch (err) { return sendError(res, err); }
};

export const createComment = async (req, res) => {
  try {
    const { postId } = validatePostId(req.params);
    const body = validateCreateComment(req.body);
    let parentComment = null;
    if (body.parent_id) {
      parentComment = await CommentModel.getParentCommentPostId(body.parent_id);
      if (!parentComment || parentComment.post_id !== postId) {
        return res.status(400).json({ success: false, message: 'Invalid parent comment' });
      }
    }
    const moderation = await moderateComment({ content: body.content });
    const comment = await CommentModel.createComment({
      postId,
      userId: req.user.id,
      parentId: body.parent_id || null,
      content: body.content,
      isFlagged: moderation.isFlagged,
      flaggedBy: moderation.isFlagged ? (moderation.flaggedBy || 'local') : null,
      flagReason: buildFlagReason(moderation),
    });
    const fullComment = await CommentModel.getCommentById(comment.id);
    const post = await PostModel.getPostById(postId);

    if (moderation.isFlagged) {
      return res.status(201).json({
        success: true,
        data: fullComment,
        moderation: {
          is_flagged: true,
          status: 'under_review',
          message: 'Your comment was submitted and is under review. It will appear after approval.',
        },
      });
    }

    const commentCount = Number(post.comment_count) || 0;
    emitCommentCreated(req.io, {
      comment: fullComment,
      topic_tag: post.topic_tag,
      postId,
      commentCount,
    });
    try {
      if (body.parent_id && parentComment) {
        await handleReplyNotification(req.io, {
          actorId: req.user.id,
          parentCommentOwnerId: parentComment.user_id,
          postId,
          commentId: comment.id,
        });
      } else {
        await handleCommentNotification(req.io, {
          actorId: req.user.id, postOwnerId: post.user_id, postId
        });
      }
    } catch (notificationErr) {
      console.error("Comment notification error:", notificationErr.message);
    }
    return res.status(201).json({
      success: true,
      data: fullComment,
      meta: { comment_count: commentCount },
    });
  } catch (err) { return sendError(res, err); }
};

export const getComments = async (req, res) => {
  try {
    const { postId } = validatePostId(req.params);
    if (!req.user?.id) {
      return res.status(401).json({
        success: false,
        message: "Unauthorized"
      });
    }
    const comments = await CommentModel.getCommentsForPost({
      postId,
      userId: req.user.id
    });
    const nestedComments = buildCommentTree(comments);
    return res.json({ success: true, data: nestedComments });
  } catch (err) {
    console.error("getComments error:", err);
    return sendError(res, err);
  }
};

export const updateComment = async (req, res) => {
  try {
    const { commentId } = validateCommentId(req.params);
    const body = validateUpdateComment(req.body);
    const moderation = await moderateComment({ content: body.content });
    const updated = await CommentModel.updateComment({
      commentId,
      userId: req.user.id,
      content: body.content,
      isFlagged: moderation.isFlagged,
      flaggedBy: moderation.isFlagged ? (moderation.flaggedBy || 'local') : null,
      flagReason: buildFlagReason(moderation),
    });
    if (!updated) return res.status(404).json({ success: false, message: 'Comment not found or unauthorized' });
    const fullComment = await CommentModel.getCommentById(commentId);
    if (moderation.isFlagged) {
      return res.json({
        success: true,
        data: fullComment,
        moderation: {
          is_flagged: true,
          status: 'under_review',
          message: 'Your updated comment is under review and hidden from the thread.',
        },
      });
    }
    return res.json({ success: true, data: fullComment });
  } catch (err) { return sendError(res, err); }
};

export const deleteComment = async (req, res) => {
  try {
    const { commentId } = validateCommentId(req.params);
    const deleted = await CommentModel.softDeleteComment({ commentId, userId: req.user.id });
    if (!deleted) return res.status(404).json({ success: false, message: 'Comment not found or unauthorized' });
    const post = await PostModel.getPostById(deleted.post_id);
    const commentCount = Number(post?.comment_count) || 0;
    return res.json({
      success: true,
      message: 'Comment deleted successfully',
      meta: { comment_count: commentCount, post_id: deleted.post_id },
    });
  } catch (err) { return sendError(res, err); }
};

export const toggleCommentLike = async (req, res) => {
  try {
    const { commentId } = validateCommentId(req.params);
    const result = await LikeModel.toggleCommentLike({ commentId, userId: req.user.id });
    const likeCount = await LikeModel.getCommentLikeCount(commentId);
    const comment = await CommentModel.getCommentById(commentId);
    const post = await PostModel.getPostById(comment.post_id);
    emitCommentLiked(req.io, { commentId, userId: req.user.id, topic_tag: post.topic_tag, likeCount });
    return res.json({ success: true, data: { ...result, like_count: likeCount } });
  } catch (err) { return sendError(res, err); }
};

export const getOnlineUsers = async (req, res) => {
  try {
    const onlineCount = await getOnlineCount();
    return res.json({ success: true, data: { online_count: onlineCount } });
  } catch (err) { return sendError(res, err); }
};

export const sharePost = async (req, res) => {
  try {
    const { postId } = validatePostId(req.params);
    const body = validateSharePost(req.body);
    const post = await PostModel.getPostById(postId);
    if (!post) return res.status(404).json({ success: false, message: 'Post not found' });
    await ShareModel.recordShare({ postId, userId: req.user.id, platform: body.platform });
    return res.json({ success: true, message: 'Share recorded' });
  } catch (err) { return sendError(res, err); }
};

export const adminGetPosts = async (req, res) => {
  try {
    const query = validateGetPosts(req.query);
    const page = Number(query.page || 1);
    const limit = ADMIN_PAGE_LIMIT || 10;
    const offset = (page - 1) * limit;
    const [stats, postData] = await Promise.all([
      PostModel.getAdminPostStats({
        search: query.search,
        filter: query.filter,
        topicTag: query.topic_tag
      }),
      PostModel.getPostsPaginated({
        topicTag: query.topic_tag,
        filter: query.filter,
        search: query.search,
        limit,
        offset,
        userId: req.user?.id,
      }),
    ]);
    return res.json({
      success: true,
      data: postData.posts,
      stats,
      meta: buildPagination({ page, limit, total: postData.total }),
    });
  } catch (err) {
    console.log("Error in adminGetPosts controller: ", err);
    return sendError(res, err);
  }
};

// Human moderation (Admin Community page) — no AI call
export const adminFlagPost = async (req, res) => {
  try {
    const { postId } = validatePostId(req.params);
    const body = validateAdminFlagPost(req.body);
    const post = await PostModel.getPostWithUserEmail(postId);
    if (!post) return res.status(404).json({ success: false, message: 'Post not found' });
    const adminFeedback = body.reason?.trim() || DEFAULT_MODERATION_REASON;
    await PostModel.flagPost({ postId, flaggedBy: 'admin', flagReason: adminFeedback });
    emitPostRemovedFromFeed(req.io, postId);
    await sendPostFlaggedEmail({ email: post.email, userName: post.full_name, postTitle: post.title, adminFeedback });
    await FlagModel.insertModerationLog({ adminId: req.user.id, targetId: postId, action: 'flag', adminFeedback, emailSent: true });
    await handleModerationNotification(req.io, { postId, postOwnerId: post.user_id, adminFeedback, action: 'flag' });
    return res.json({ success: true, message: 'Post flagged' });
  } catch (err) {
    console.log("Error in adminFlagPost...", err)
    return sendError(res, err);
  }
};

export const adminUnflagPost = async (req, res) => {
  try {
    const { postId } = validatePostId(req.params);
    const post = await PostModel.getPostById(postId);
    if (!post) return res.status(404).json({ success: false, message: 'Post not found' });
    const unflagged = await PostModel.unflagPost(postId);
    if (!unflagged) return res.status(404).json({ success: false, message: 'Post not found' });
    await FlagModel.insertModerationLog({ adminId: req.user.id, targetId: postId, action: 'unflag' });
    await handleModerationNotification(req.io, { postId, postOwnerId: post.user_id, action: 'unflag' });
    const fullPost = await PostModel.getPostById(postId);
    if (fullPost) emitPostCreated(req.io, fullPost);
    return res.json({ success: true, data: unflagged });
  } catch (err) {
    console.log("Error in adminUnFlagPost...", err)
    return sendError(res, err);
  }
};

export const adminDeletePost = async (req, res) => {
  try {
    const { postId } = validatePostId(req.params);
    const body = validateAdminDeletePost(req.body);
    const post = await PostModel.getPostWithUserEmail(postId);
    if (!post) return res.status(404).json({ success: false, message: 'Post not found' });
    const adminFeedback = body.reason?.trim() || DEFAULT_MODERATION_REASON;
    await PostModel.adminDeletePost(postId);
    await sendPostFlaggedEmail({ email: post.email, userName: post.full_name, postTitle: post.title, adminFeedback });
    await FlagModel.insertModerationLog({ adminId: req.user.id, targetId: postId, action: 'delete', adminFeedback, emailSent: true });
    await handleModerationNotification(req.io, { postId, postOwnerId: post.user_id, adminFeedback, action: 'delete' });
    return res.json({ success: true, message: 'Post deleted' });
  } catch (err) { return sendError(res, err); }
};

// Announcements: admin pins up to MAX_PINNED_POSTS clean posts to the top of the feed.
export const adminPinPost = async (req, res) => {
  try {
    const { postId } = validatePostId(req.params);
    const post = await PostModel.getPostById(postId);
    if (!post) return res.status(404).json({ success: false, message: 'Post not found' });
    if (post.is_flagged) {
      return res.status(400).json({ success: false, message: 'A flagged post cannot be pinned' });
    }
    if (!post.pinned_at) {
      const pinnedCount = await PostModel.countPinnedPosts();
      if (pinnedCount >= MAX_PINNED_POSTS) {
        return res.status(400).json({
          success: false,
          message: `You can pin at most ${MAX_PINNED_POSTS} posts. Unpin one first.`,
        });
      }
    }
    const pinned = await PostModel.pinPost(postId);
    if (!pinned) return res.status(404).json({ success: false, message: 'Post not found' });
    return res.json({ success: true, data: pinned });
  } catch (err) { return sendError(res, err); }
};

export const adminUnpinPost = async (req, res) => {
  try {
    const { postId } = validatePostId(req.params);
    const unpinned = await PostModel.unpinPost(postId);
    if (!unpinned) return res.status(404).json({ success: false, message: 'Post not found' });
    return res.json({ success: true, data: unpinned });
  } catch (err) { return sendError(res, err); }
};


const LIKES_PAGE_LIMIT = 20;

const parsePage = (query) => {
  const page = Number.parseInt(query?.page, 10);
  return Number.isFinite(page) && page > 0 ? page : 1;
};

// Who liked a post. Flagged posts are visible to their owner and admins only (same rule as post detail).
export const getPostLikes = async (req, res) => {
  try {
    const { postId } = validatePostId(req.params);
    const post = await PostModel.getPostById(postId);
    if (!post) return res.status(404).json({ success: false, message: 'Post not found' });
    if (post.is_flagged && post.user_id !== req.user.id && req.user.role !== 'admin') {
      return res.status(404).json({ success: false, message: 'Post not found' });
    }
    const page = parsePage(req.query);
    const { users, total } = await LikeModel.getPostLikers({
      postId, limit: LIKES_PAGE_LIMIT, offset: (page - 1) * LIKES_PAGE_LIMIT,
    });
    return res.json({ success: true, data: users, meta: buildPagination({ page, limit: LIKES_PAGE_LIMIT, total }) });
  } catch (err) { return sendError(res, err); }
};

export const getCommentLikes = async (req, res) => {
  try {
    const { commentId } = validateCommentId(req.params);
    const comment = await CommentModel.getCommentById(commentId);
    if (!comment) return res.status(404).json({ success: false, message: 'Comment not found' });
    const post = await PostModel.getPostById(comment.post_id);
    if (!post || (post.is_flagged && post.user_id !== req.user.id && req.user.role !== 'admin')) {
      return res.status(404).json({ success: false, message: 'Comment not found' });
    }
    const page = parsePage(req.query);
    const { users, total } = await LikeModel.getCommentLikers({
      commentId, limit: LIKES_PAGE_LIMIT, offset: (page - 1) * LIKES_PAGE_LIMIT,
    });
    return res.json({ success: true, data: users, meta: buildPagination({ page, limit: LIKES_PAGE_LIMIT, total }) });
  } catch (err) { return sendError(res, err); }
};


// ---- User controls: hide / mute a post, block a user, report a post ----

const loadVisiblePost = async (req, res) => {
  const { postId } = validatePostId(req.params);
  const post = await PostModel.getPostById(postId);
  if (!post || (post.is_flagged && post.user_id !== req.user.id && req.user.role !== 'admin')) {
    res.status(404).json({ success: false, message: 'Post not found' });
    return null;
  }
  return post;
};

export const hidePost = async (req, res) => {
  try {
    const post = await loadVisiblePost(req, res);
    if (!post) return;
    await ControlModel.hidePost({ userId: req.user.id, postId: post.id });
    return res.json({ success: true, message: 'Post hidden' });
  } catch (err) { return sendError(res, err); }
};

export const unhidePost = async (req, res) => {
  try {
    const { postId } = validatePostId(req.params);
    await ControlModel.unhidePost({ userId: req.user.id, postId });
    return res.json({ success: true, message: 'Post is visible again' });
  } catch (err) { return sendError(res, err); }
};

export const mutePost = async (req, res) => {
  try {
    const post = await loadVisiblePost(req, res);
    if (!post) return;
    await ControlModel.mutePost({ userId: req.user.id, postId: post.id });
    return res.json({ success: true, message: 'Notifications muted for this post' });
  } catch (err) { return sendError(res, err); }
};

export const unmutePost = async (req, res) => {
  try {
    const { postId } = validatePostId(req.params);
    await ControlModel.unmutePost({ userId: req.user.id, postId });
    return res.json({ success: true, message: 'Notifications turned on for this post' });
  } catch (err) { return sendError(res, err); }
};

export const blockUser = async (req, res) => {
  try {
    const { userId } = validateUserIdParam(req.params);
    if (userId === req.user.id) {
      return res.status(400).json({ success: false, message: 'You cannot block yourself' });
    }
    const target = await ControlModel.getUserBasic(userId);
    if (!target) return res.status(404).json({ success: false, message: 'User not found' });
    if (target.role === 'admin') {
      return res.status(400).json({ success: false, message: 'Admins cannot be blocked' });
    }
    await ControlModel.blockUser({ blockerId: req.user.id, blockedId: userId });
    return res.json({ success: true, message: `${target.full_name} is blocked` });
  } catch (err) { return sendError(res, err); }
};

export const unblockUser = async (req, res) => {
  try {
    const { userId } = validateUserIdParam(req.params);
    await ControlModel.unblockUser({ blockerId: req.user.id, blockedId: userId });
    return res.json({ success: true, message: 'User unblocked' });
  } catch (err) { return sendError(res, err); }
};

export const getBlockedUsers = async (req, res) => {
  try {
    const users = await ControlModel.listBlockedUsers(req.user.id);
    return res.json({ success: true, data: users });
  } catch (err) { return sendError(res, err); }
};

// A report goes to the admins; once REPORT_FLAG_THRESHOLD users reported it, the post is hidden
// from the feed and lands in the flagged queue (admin can restore it).
export const reportPost = async (req, res) => {
  try {
    const post = await loadVisiblePost(req, res);
    if (!post) return;
    if (post.user_id === req.user.id) {
      return res.status(400).json({ success: false, message: 'You cannot report your own post' });
    }
    const body = validateReportPost(req.body);
    const reason = body.reason?.trim() || null;
    const created = await ControlModel.createReport({ postId: post.id, reporterId: req.user.id, reason });
    if (!created) {
      return res.status(409).json({ success: false, message: 'You already reported this post' });
    }
    let flagged = Boolean(post.is_flagged);
    if (!flagged) {
      const total = await ControlModel.countReports(post.id);
      if (total >= REPORT_FLAG_THRESHOLD) {
        const flagReason = `Reported by ${total} ${total === 1 ? 'user' : 'users'}${reason ? `: ${reason}` : ''}`;
        await PostModel.flagPost({ postId: post.id, flaggedBy: 'local', flagReason });
        emitPostRemovedFromFeed(req.io, post.id);
        await handleModerationNotification(req.io, {
          postId: post.id,
          postOwnerId: post.user_id,
          adminFeedback: 'Your post was reported by community members and is under review.',
          action: 'flag',
        }).catch(console.error);
        flagged = true;
      }
    }
    handleAdminPostReportedNotification(req.io, { post, reporterId: req.user.id, reason, flagged }).catch(console.error);
    return res.status(201).json({
      success: true,
      message: flagged ? 'Thanks. The post is hidden while admins review it.' : 'Thanks. Admins will review this post.',
      data: { flagged },
    });
  } catch (err) { return sendError(res, err); }
};
