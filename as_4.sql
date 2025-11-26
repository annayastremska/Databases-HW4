DROP TABLE IF EXISTS game_categories;
DROP TABLE IF EXISTS game_genres;
DROP TABLE IF EXISTS clean_games;
DROP TABLE IF EXISTS unnested_games;
DROP TABLE IF EXISTS detailed_reviews;
DROP TABLE IF EXISTS clean_reviews;
DROP TABLE IF EXISTS game_summary;
DROP TABLE IF EXISTS app_reviews;
DROP TABLE IF EXISTS unnested_reviews;
DROP TABLE IF EXISTS raw_games;
DROP TABLE IF EXISTS raw_reviews;

-- step 1: loading datasets

-- reviews
CREATE TABLE raw_reviews AS
SELECT * FROM read_json_auto('C:\Users\Lenovo\Desktop\sql\steam_2025_5k-dataset-reviews_20250901.json',
                             maximum_object_size = 134217729);

-- games
CREATE TABLE raw_games AS
SELECT * FROM read_json_auto('C:\Users\Lenovo\Desktop\sql\as_4_dataset.json',
                             maximum_object_size = 134217729);

DESCRIBE raw_reviews;
DESCRIBE raw_games;

-- step 2 - REVIEWS: first unnest (unnesting the reviews column. metadata unchanged)
CREATE TABLE unnested_reviews AS
SELECT
    UNNEST(reviews) AS review_struct
FROM raw_reviews;

-- extracting appid and review_data separately (splitting into 2 columns)
CREATE TABLE app_reviews AS
SELECT
    review_struct.appid AS app_id,
    review_struct.review_data AS review_data
FROM unnested_reviews;

-- extract query_summery from the 2nd column review_data (creating individual columns)
CREATE TABLE game_summary AS
SELECT
    app_id,
    review_data.success AS api_success,
    review_data.query_summary.num_reviews AS num_reviews,
    review_data.query_summary.review_score AS review_score,
    review_data.query_summary.review_score_desc AS review_score_desc,
    review_data.query_summary.total_positive AS total_positive,
    review_data.query_summary.total_negative AS total_negative,
    review_data.query_summary.total_reviews AS total_reviews
FROM app_reviews;

-- unnesting the reviews array within another review array...
CREATE TABLE clean_reviews AS
SELECT
    ar.app_id,
    UNNEST(ar.review_data.reviews) AS review
FROM app_reviews ar;

-- extracting everything from the reviews within reviews
CREATE TABLE detailed_reviews AS
SELECT
    app_id,
    review.recommendationid AS recommendation_id,
    review.author.steamid AS steam_id,
    review.author.num_games_owned AS num_games_owned,
    review.author.num_reviews AS author_num_reviews,
    review.author.playtime_forever AS playtime_forever,
    review.author.playtime_last_two_weeks AS playtime_last_two_weeks,
    review.author.playtime_at_review AS playtime_at_review,
    review.author.last_played AS last_played,
    review.language AS language,
    review.review AS review_text,
    review.timestamp_created AS timestamp_created,
    review.timestamp_updated AS timestamp_updated,
    review.voted_up AS voted_up,
    review.votes_up AS votes_up,
    review.votes_funny AS votes_funny,
    review.comment_count AS comment_count,
    review.steam_purchase AS steam_purchase,
    review.received_for_free AS received_for_free,
    review.written_during_early_access AS written_during_early_access,
    review.primarily_steam_deck AS primarily_steam_deck,
    review.developer_response AS developer_response,
    -- converting timestamps to readable dates
    to_timestamp(review.timestamp_created) AS review_created_date,
    to_timestamp(review.timestamp_updated) AS review_updated_date,
    EXTRACT(YEAR FROM to_timestamp(review.timestamp_created)) AS review_year,
    EXTRACT(MONTH FROM to_timestamp(review.timestamp_created)) AS review_month
FROM clean_reviews;

-- merge game_summary aggregate stats with detailed individual reviews
CREATE TABLE reviews_complete AS
SELECT
    dr.*,
    -- Add aggregate stats from game_summary
    gs.api_success,
    gs.num_reviews,
    gs.review_score,
    gs.review_score_desc,
    gs.total_positive,
    gs.total_negative,
    gs.total_reviews
FROM detailed_reviews dr
LEFT JOIN game_summary gs ON dr.app_id = gs.app_id;

-- step 3 - GAMES: unnesting the games array. metadata unchanged
CREATE TABLE unnested_games AS
SELECT
    UNNEST(games) AS game_struct
FROM raw_games;

-- extracting appid and app details
CREATE TABLE clean_games AS
SELECT
    game_struct.appid AS app_id,
    game_struct.name_from_applist AS name_from_applist,
    game_struct.app_details.appid AS details_appid,
    game_struct.app_details.success AS api_success,
    game_struct.app_details.data.name AS game_name,
    game_struct.app_details.data.type AS game_type,
    game_struct.app_details.data.steam_appid AS steam_appid,
    game_struct.app_details.data.required_age AS required_age,
    game_struct.app_details.data.is_free AS is_free,
    game_struct.app_details.data.detailed_description AS detailed_description,
    game_struct.app_details.data.short_description AS short_description,
    game_struct.app_details.data.developers AS developers,
    game_struct.app_details.data.publishers AS publishers,
    game_struct.app_details.data.release_date.date AS release_date,
    game_struct.app_details.data.release_date.coming_soon AS coming_soon,
    game_struct.app_details.data.price_overview.currency AS currency,
    game_struct.app_details.data.price_overview.initial AS price_initial,
    game_struct.app_details.data.price_overview.final AS price_final,
    game_struct.app_details.data.price_overview.discount_percent AS discount_percent,
    game_struct.app_details.data.price_overview.initial_formatted AS price_formatted,
    game_struct.app_details.data.controller_support AS controller_support,
    game_struct.app_details.data.metacritic.score AS metacritic_score,
    game_struct.app_details.data.recommendations.total AS steam_recommendations,
    game_struct.app_details.data.achievements.total AS total_achievements,
    -- extracting genres (array)
    game_struct.app_details.data.genres AS genres,
    -- extract categories (array)
    game_struct.app_details.data.categories AS categories,
    game_struct.app_details.data.platforms.windows AS windows_support,
    game_struct.app_details.data.platforms.mac AS mac_support,
    game_struct.app_details.data.platforms.linux AS linux_support
FROM unnested_games;

-- creating a flattened genres table
CREATE TABLE game_genres AS
SELECT
    app_id,
    game_name,
    UNNEST(genres) AS genre
FROM clean_games
WHERE genres IS NOT NULL;

-- creating a flattened categories table
CREATE TABLE game_categories AS
SELECT
    app_id,
    game_name,
    UNNEST(categories) AS category
FROM clean_games
WHERE categories IS NOT NULL;

-- insight 1: top 20 games by number of reviews
SELECT
    rc.app_id,
    COALESCE(cg.game_name, cg.name_from_applist) AS game_name,
    COUNT(*) AS review_count,
    SUM(CASE WHEN rc.voted_up THEN 1 ELSE 0 END) AS positive_reviews,
    SUM(CASE WHEN NOT rc.voted_up THEN 1 ELSE 0 END) AS negative_reviews,
    ROUND(SUM(CASE WHEN rc.voted_up THEN 1 ELSE 0 END) * 100.0 / COUNT(*), 2) AS positive_percentage,
    cg.price_formatted,
    cg.metacritic_score
FROM reviews_complete rc
LEFT JOIN clean_games cg ON rc.app_id = cg.app_id
GROUP BY rc.app_id, cg.game_name, cg.name_from_applist, cg.price_formatted, cg.metacritic_score
ORDER BY review_count DESC
LIMIT 20;

-- these are the most reviewed games in the dataset, showing the highest level of player engagement.
    -- top 1: DmC: Devil May Cry


-- insight 2: distribution of game release years
SELECT
    CAST(REGEXP_EXTRACT(release_date, '(\d{4})') AS INTEGER) AS release_year,
    COUNT(*) AS game_count,
    ROUND(COUNT(*) * 100.0 / SUM(COUNT(*)) OVER(), 2) AS percentage -- what % of all games released in that year
FROM clean_games
WHERE release_date IS NOT NULL
    AND release_date != ''
    AND coming_soon = false
    AND REGEXP_EXTRACT(release_date, '(\d{4})') IS NOT NULL
GROUP BY release_year
ORDER BY release_year DESC;

-- shows the temporal distribution of game releases, revealing the years with the highest numbers of released games.
    -- top 1: 2024

-- insight 3: average price by genre
SELECT
    genre.description AS genre_name,
    COUNT(DISTINCT gg.app_id) AS game_count,
    ROUND(AVG(cg.price_final / 100.0), 2) AS avg_price_usd,
    ROUND(MIN(cg.price_final / 100.0), 2) AS min_price_usd,
    ROUND(MAX(cg.price_final / 100.0), 2) AS max_price_usd
FROM game_genres gg
LEFT JOIN clean_games cg ON gg.app_id = cg.app_id
WHERE cg.price_final IS NOT NULL
    AND cg.price_final > 0
GROUP BY genre.description
HAVING COUNT(DISTINCT gg.app_id) >= 5  -- only genres with at least 5 games
ORDER BY avg_price_usd DESC;

-- shows which genres are generally more expansive. top 1: Animation & Modeling

-- insight 4: most common categories
-- ============================================
SELECT
    category.description AS category_tag,
    COUNT(DISTINCT gc.app_id) AS game_count,
    ROUND(COUNT(DISTINCT gc.app_id) * 100.0 / (SELECT COUNT(DISTINCT app_id) FROM clean_games), 2) AS percentage_of_games
-- what % of all games does this category hold
FROM game_categories gc
GROUP BY category.description
ORDER BY game_count DESC
LIMIT 20;

-- shows the most played games by category. top 1: single player

-- for Tableau viz (2nd insight)
COPY (
    SELECT
        CAST(REGEXP_EXTRACT(release_date, '(\d{4})') AS INTEGER) AS release_year,
        COUNT(*) AS game_count,
        ROUND(COUNT(*) * 100.0 / SUM(COUNT(*)) OVER(), 2) AS percentage
    FROM clean_games
    WHERE release_date IS NOT NULL
        AND release_date != ''
        AND coming_soon = false
        AND REGEXP_EXTRACT(release_date, '(\d{4})') IS NOT NULL
    GROUP BY release_year
    ORDER BY release_year DESC
) TO 'C:\Users\Lenovo\Desktop\sql\release_years_distribution.csv' (HEADER, DELIMITER ',');