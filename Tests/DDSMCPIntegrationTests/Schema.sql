-- The test schema mirrors the example given in the design brief.

CREATE TABLE trader (
    id   bigint PRIMARY KEY,
    name varchar NOT NULL
);

CREATE TABLE venue (
    id   bigint PRIMARY KEY,
    name varchar NOT NULL
);

CREATE TABLE instrument (
    id       bigint PRIMARY KEY,
    name     varchar NOT NULL,
    venue_id bigint NOT NULL REFERENCES venue(id)
);

CREATE TABLE trade (
    id            bigint PRIMARY KEY,
    volume        numeric(12,5) NOT NULL,
    price         numeric(12,5) NOT NULL,
    instrument_id bigint NOT NULL REFERENCES instrument(id),
    "timestamp"   timestamp with time zone NOT NULL,
    trader_id     bigint NOT NULL REFERENCES trader(id)
);

CREATE TABLE portfolio (
    id   bigint PRIMARY KEY,
    name varchar NOT NULL
);

CREATE TABLE trades_in_portfolio (
    portfolio_id bigint NOT NULL REFERENCES portfolio(id),
    trade_id     bigint NOT NULL REFERENCES trade(id),
    PRIMARY KEY (portfolio_id, trade_id)
);

INSERT INTO trader VALUES (1, 'Alice'), (2, 'Bob');
INSERT INTO venue VALUES (1, 'NYSE'), (2, 'NASDAQ');
INSERT INTO instrument VALUES
    (1, 'AAPL', 2),
    (2, 'IBM',  1);
INSERT INTO trade VALUES
    (1, 100,  150.25, 1, '2026-04-01T10:00:00+00:00', 1),
    (2, 50,   151.10, 1, '2026-04-01T10:05:00+00:00', 2),
    (3, 75,   200.00, 2, '2026-04-01T11:00:00+00:00', 1);
INSERT INTO portfolio VALUES (1, 'Tech'), (2, 'Industrials');
INSERT INTO trades_in_portfolio VALUES (1, 1), (1, 3), (2, 2);
