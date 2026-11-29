"""
Rule-based matching between lost reports and found reports.

Each pair of items gets a similarity score out of 100:
    category     30 points  (same category or not)
    title        25 points  (shared keywords)
    description  20 points  (shared keywords in title + description together,
                             since one person's title is often in the other's description)
    location     15 points  (shared keywords, e.g. "Olin" vs "Olin Library 2nd floor")
    date         10 points  (was it found soon after it was lost?)

The score means "these reports look similar". It is NOT proof of ownership
and NOT a probability. The finder (or the desk) still decides who gets the item.

Only the public fields are compared. A lost report's private_details are never
used here, so nothing about them can leak through a match.
"""

import string

CATEGORY_POINTS = 30
TITLE_POINTS = 25
DESCRIPTION_POINTS = 20
LOCATION_POINTS = 15
DATE_POINTS = 10

# A match needs more than just the same category (30 points). Since users
# can't browse, a low bar would let someone see every item in a category
# just by posting a vague lost report.
MIN_MATCH_SCORE = 45
# Most matches saved for one new lost report
MAX_MATCHES = 10

# Common words that shouldn't count as a match
STOPWORDS = {
    "a", "an", "and", "the", "of", "in", "on", "at", "to", "for", "with",
    "my", "it", "is", "was", "near", "by", "from", "this", "that", "i",
    "lost", "found", "some", "has", "had", "or",
}


def keywords(text):
    """
    Turns text into a set of lowercase words, without punctuation or stopwords.
    A trailing "s" is dropped so "keys" matches "key" and "stickers" matches "sticker".
    "Black iPhone, cracked screens!" -> {"black", "iphone", "cracked", "screen"}
    """
    if text is None:
        return set()
    text = text.lower()
    for char in string.punctuation:
        text = text.replace(char, " ")

    words = set()
    for word in text.split():
        if word in STOPWORDS:
            continue
        if len(word) > 3 and word.endswith("s"):
            word = word[:-1]
        words.add(word)
    return words


def word_overlap(text_a, text_b):
    """
    Jaccard similarity: shared keywords divided by all keywords. Between 0 and 1.
    """
    words_a = keywords(text_a)
    words_b = keywords(text_b)
    if len(words_a) == 0 or len(words_b) == 0:
        return 0
    return len(words_a & words_b) / len(words_a | words_b)


def location_overlap(location_a, location_b):
    """
    Like word_overlap, but divides by the shorter location, so a vague location
    ("Olin") still fully matches a specific one ("Olin Library 2nd floor").
    """
    words_a = keywords(location_a)
    words_b = keywords(location_b)
    if len(words_a) == 0 or len(words_b) == 0:
        return 0
    return len(words_a & words_b) / min(len(words_a), len(words_b))


def date_score(lost_date, found_date):
    """
    Between 0 and 1. Full score if the item was found 0-3 days after it was lost,
    shrinking to 0 at 30 days. Found more than a day *before* it was lost gives 0.
    (One day of slack covers people guessing the date wrong.)
    """
    days_apart = (found_date - lost_date).days
    if days_apart < -1:
        return 0
    if days_apart <= 3:
        return 1
    if days_apart >= 30:
        return 0
    return (30 - days_apart) / 27


def score_match(lost_item, found_item):
    """
    Scores one lost item against one found item.
    Returns the total score and how many points each part contributed.
    """
    breakdown = {
        "category": CATEGORY_POINTS if lost_item.category == found_item.category else 0,
        "title": TITLE_POINTS * word_overlap(lost_item.title, found_item.title),
        "description": DESCRIPTION_POINTS
        * word_overlap(
            lost_item.title + " " + lost_item.description,
            found_item.title + " " + found_item.description,
        ),
        "location": LOCATION_POINTS * location_overlap(lost_item.location, found_item.location),
        "date": DATE_POINTS * date_score(lost_item.item_date, found_item.item_date),
    }
    for part in breakdown:
        breakdown[part] = round(breakdown[part], 1)

    return {
        "score": round(sum(breakdown.values()), 1),
        "breakdown": breakdown,
    }


def find_matches(item, candidates, limit=MAX_MATCHES, min_score=MIN_MATCH_SCORE):
    """
    Ranks candidate items against one item, best match first.
    If item is a lost report, candidates should be found reports, and vice versa.
    Returns a list of (candidate, result) pairs where result comes from score_match.
    Pass limit=None to keep every match above min_score.
    """
    matches = []
    for candidate in candidates:
        if item.type == "lost":
            result = score_match(item, candidate)
        else:
            result = score_match(candidate, item)

        if result["score"] >= min_score:
            matches.append((candidate, result))

    matches.sort(key=lambda match: match[1]["score"], reverse=True)
    if limit is None:
        return matches
    return matches[:limit]
