-- ==================================================
--                   tablespaces
-- ==================================================

CREATE TABLESPACE fast_ssd LOCATION 'C:/tablespaces/fast';
CREATE TABLESPACE slow_hdd LOCATION 'C:/tablespaces/slow';



-- ==================================================
--                     schemas
-- ==================================================

CREATE SCHEMA ref;         -- справочники 
CREATE SCHEMA core;        -- основное, товары
CREATE SCHEMA analytics;   -- аналитика и отчёты
CREATE SCHEMA archive;     -- архивные данные



-- ==================================================
--                     tables
-- ==================================================

/* 1. Таблица: Категории товаров */
CREATE TABLE ref.categories (
    id SERIAL PRIMARY KEY,
    name VARCHAR(100) NOT NULL,
    description TEXT
) TABLESPACE slow_hdd;

/* 2. Таблица: Бренды (производители) */
CREATE TABLE ref.brands (
    id SERIAL PRIMARY KEY,
    name VARCHAR(100) NOT NULL UNIQUE,
    country VARCHAR(50)
) TABLESPACE slow_hdd;

/* 3. Таблица: Типы характеристик (атрибутов) */
CREATE TABLE ref.attributes (
    id SERIAL PRIMARY KEY,
    name VARCHAR(100) NOT NULL UNIQUE
) TABLESPACE slow_hdd;

/* 4. Таблица: Пользователи (покупатели) */
CREATE TABLE core.users (
    id SERIAL PRIMARY KEY,
    full_name VARCHAR(150) NOT NULL,
    email VARCHAR(150) NOT NULL UNIQUE,
    PASSWORD VARCHAR(20) NOT NULL
) TABLESPACE fast_ssd;

/* 5. Таблица: Товары */
CREATE TABLE core.products (
    id SERIAL PRIMARY KEY,
    name VARCHAR(200) NOT NULL,
    price DECIMAL(10, 2) NOT NULL CHECK (price >= 0),
    category_id INTEGER NOT NULL REFERENCES ref.categories(id) ON DELETE RESTRICT,
    brand_id INTEGER NOT NULL REFERENCES ref.brands(id) ON DELETE RESTRICT,
    description TEXT
) TABLESPACE fast_ssd;

/* 6. Таблица: Значения характеристик для товаров */
CREATE TABLE core.product_attributes (
    product_id INTEGER REFERENCES core.products(id) ON DELETE CASCADE,
    attribute_id INTEGER REFERENCES ref.attributes(id) ON DELETE CASCADE,
    value VARCHAR(100) NOT NULL,
    PRIMARY KEY (product_id, attribute_id)
) TABLESPACE fast_ssd;

/* 7. Таблица: Заказы */
CREATE TABLE core.orders (
    id SERIAL PRIMARY KEY,
    user_id INTEGER NOT NULL REFERENCES core.users(id) ON DELETE RESTRICT,
    order_date TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    status VARCHAR(50) DEFAULT 'новый' CHECK (status IN ('новый', 'оплачен', 'доставлен', 'отменён'))
) TABLESPACE fast_ssd;

/* 8. Таблица: Состав заказа */
CREATE TABLE core.order_items (
    order_id INTEGER REFERENCES core.orders(id) ON DELETE CASCADE,
    product_id INTEGER REFERENCES core.products(id) ON DELETE RESTRICT,
    quantity INTEGER NOT NULL CHECK (quantity > 0),
    price_at_purchase DECIMAL(10, 2) NOT NULL, -- цена на момент покупки
    PRIMARY KEY (order_id, product_id)
) TABLESPACE fast_ssd;

/* 9. Таблица: Архивные заказы */
CREATE TABLE archive.archive_orders (                                                              -- добавить триггер для автоматического добавления в архив
    id INTEGER PRIMARY KEY,  
    user_id INTEGER NOT NULL REFERENCES core.users(id) ON DELETE RESTRICT, 
    order_date TIMESTAMP,
    status VARCHAR(50),
    archived_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
) TABLESPACE slow_hdd;

/* 10. Таблица: Состав архивных заказов */
CREATE TABLE archive.archive_order_items (
    order_id INTEGER NOT NULL REFERENCES archive.archive_orders(id) ON DELETE CASCADE,  -- ссылка на архивный заказ
    product_id INTEGER NOT NULL,
    quantity INTEGER NOT NULL,
    price_at_purchase DECIMAL(10,2) NOT NULL,
    PRIMARY KEY (order_id, product_id)
) TABLESPACE slow_hdd;



-- ==================================================
--               functions and triggers
-- ==================================================

-- 1. Функция архивации заказов
CREATE OR REPLACE FUNCTION core.archive_old_orders()
RETURNS void AS
$$
BEGIN
    -- Копируем заказы в архив (доставленные и отменённые старше 6 месяцев)
    INSERT INTO archive.archive_orders(id, user_id, order_date, status, archived_at)
    SELECT id, user_id, order_date, status, NOW()
    FROM core.orders
    WHERE status IN ('доставлен', 'отменён')
      AND order_date < NOW() - INTERVAL '6 months';

    -- Копируем позиции заказов в архив
    INSERT INTO archive.archive_order_items(order_id, product_id, quantity, price_at_purchase)
    SELECT oi.order_id, oi.product_id, oi.quantity, oi.price_at_purchase
    FROM core.order_items oi
    JOIN core.orders o ON o.id = oi.order_id
    WHERE o.status IN ('доставлен', 'отменён')
      AND o.order_date < NOW() - INTERVAL '6 months';

    -- Удаляем позиции заказов из основной таблицы
    DELETE FROM core.order_items
    WHERE order_id IN (
        SELECT id FROM core.orders
        WHERE status IN ('доставлен', 'отменён')
          AND order_date < NOW() - INTERVAL '6 months'
    );

    -- Удаляем заказы из основной таблицы
    DELETE FROM core.orders
    WHERE status IN ('доставлен', 'отменён')
      AND order_date < NOW() - INTERVAL '6 months';

END;
$$ LANGUAGE plpgsql;



-- ==================================================
--               Data
-- ==================================================

/* 1. Таблица: Категории товаров */
INSERT INTO ref.categories (name, description) VALUES
('Одежда', 'Футболки, толстовки, куртки и шарфы'),
('Ювелирные изделия', 'Серьги, кулоны и браслеты с эмблемой'),
('Аксессуары', 'Кепки, сумки, брелки, зонты'),
('Дом и офис', 'Кружки, подушки, настенные часы'),
('Коллекционка', 'Лимитированные издания и автографы'),
('Экипировка для спорта', 'Бутсы, мячи, тренировочные комплекты'),
('Медиа и сувениры', 'Календари, плакаты, постеры, книги');

/* 2. Таблица: Бренды (производители) */
INSERT INTO ref.brands (name, country) VALUES
('Adidas', 'Германия'),
('Arsenal Ltd', 'Великобритания'), -- сувениры
('New Era', 'США'),
('Castore', 'Великобритания'); -- одежда академии

/* 3. Таблица: Типы характеристик (атрибутов) */
INSERT INTO ref.attributes (name) VALUES
('Размер'),
('Цвет'),
('Объём (мл)'),
('Материал'),
('Вес (г)');

/* 4. Таблица: Пользователи (покупатели) */
INSERT INTO core.users (full_name, email, password)
SELECT 
    first_names.first_name || ' ' || last_names.last_name AS full_name,
    LOWER(
        REPLACE(first_names.first_name, ' ', '') || '.' || 
        REPLACE(last_names.last_name, ' ', '') || 
        row_number() OVER () || '@example.com'
    ) AS email,
    SUBSTRING(MD5(RANDOM()::TEXT || row_number() OVER ()::TEXT) FROM 1 FOR 8) AS password
FROM 
    (VALUES 
        ('Иван'), ('Алексей'), ('Сергей'), ('Дмитрий'), ('Андрей'),
        ('Михаил'), ('Артем'), ('Владимир'), ('Павел'), ('Роман'),
        ('Ольга'), ('Елена'), ('Анна'), ('Мария'), ('Наталья'),
        ('Ирина'), ('Светлана'), ('Татьяна'), ('Екатерина'), ('Юлия'),
        ('Александр'), ('Евгений'), ('Константин'), ('Станислав'), ('Григорий'),
        ('Виктор'), ('Борис'), ('Вадим'), ('Глеб'), ('Ярослав'),
        ('Людмила'), ('Галина'), ('Валентина'), ('Лариса'), ('Алла'),
        ('Вероника'), ('Диана'), ('Жанна'), ('Инна'), ('Кристина')
    ) AS first_names(first_name)
    (VALUES 
        ('Иванов'), ('Петров'), ('Сидоров'), ('Смирнов'), ('Кузнецов'),
        ('Попов'), ('Лебедев'), ('Козлов'), ('Новиков'), ('Морозов'),
        ('Волков'), ('Соловьев'), ('Васильев'), ('Зайцев'), ('Павлов'),
        ('Семенов'), ('Голубев'), ('Виноградов'), ('Богданов'), ('Воробьев'),
        ('Федоров'), ('Николаев'), ('Степанов'), ('Артемьев'), ('Григорьев'),
        ('Титов'), ('Марков'), ('Кириллов'), ('Шестаков'), ('Герасимов'),
        ('Орлов'), ('Медведев'), ('Егоров'), ('Ковалев'), ('Ильин'),
        ('Носов'), ('Жуков'), ('Власов'), ('Маслов'), ('Савельев')
    ) AS last_names(last_name)
LIMIT 1000;

/* 5. Таблица: Товары */
INSERT INTO core.products (name, price, category_id, brand_id, description)
SELECT
    product_names.name_prefix || ' ' || 
    product_types.type_name || ' ' ||
    CASE 
        WHEN product_names.name_suffix IS NOT NULL THEN product_names.name_suffix 
        ELSE '' 
    END AS name,
    
    (500 + RANDOM() * 14500)::DECIMAL(10,2) AS price,
    
    (categories.id + (seq.num % 7)) % 7 + 1 AS category_id,
    
    (brands.id + (seq.num % 4)) % 4 + 1 AS brand_id,
    
    'Официальная продукция Arsenal. ' || product_types.description ||
    ' Высокое качество, официальная лицензия.' AS description

FROM generate_series(1, 5000) AS seq(num)

CROSS JOIN (SELECT id FROM ref.categories) AS categories(id)

CROSS JOIN (SELECT id FROM ref.brands) AS brands(id)

CROSS JOIN (VALUES
    ('Домашняя', 'форма', 'футболка', '2023/24', 'Домашняя футболка для настоящих болельщиков'),
    ('Гостевая', 'форма', 'футболка', '2023/24', 'Гостевая футболка клуба'),
    ('Вратарская', 'форма', 'футболка', '2023/24', 'Вратарская футболка специального дизайна'),
    ('Тренировочная', 'футболка', NULL, NULL, 'Тренировочная футболка для ежедневных тренировок'),
    ('Элитная', 'толстовка', NULL, NULL, 'Теплая толстовка с вышитой эмблемой'),
    ('Классическая', 'кепка', NULL, NULL, 'Бейсболка с логотипом клуба'),
    ('Профессиональный', 'футбольный мяч', NULL, NULL, 'Официальный матчевый мяч'),
    ('Сувенирный', 'брелок', NULL, NULL, 'Металлический брелок с символикой'),
    ('Керамическая', 'кружка', NULL, NULL, 'Кружка для утреннего кофе'),
    ('Настенные', 'часы', NULL, NULL, 'Часы с логотипом Arsenal'),
    ('Лимитированная', 'фигурка игрока', NULL, NULL, 'Коллекционная фигурка'),
    ('Подарочное', 'издание книги', NULL, NULL, 'Иллюстрированная история клуба'),
    ('Детский', 'комплект', NULL, NULL, 'Комплект для юных болельщиков'),
    ('Взрослый', 'комплект', NULL, NULL, 'Полный комплект атрибутики'),
    ('Зимняя', 'шапка', NULL, NULL, 'Теплая вязаная шапка'),
    ('Летняя', 'панама', NULL, NULL, 'Легкая панама для жаркой погоды'),
    ('Кожаный', 'браслет', NULL, NULL, 'Стильный кожаный браслет'),
    ('Серебряный', 'кулон', NULL, NULL, 'Ювелирное изделие с эмблемой'),
    ('Большой', 'флаг', NULL, NULL, 'Флаг для трибун 150x90 см'),
    ('Карманный', 'календарь', '2024', NULL, 'Карманный календарь на 2024 год')
) AS product_types(type_name, name_prefix, name_suffix, description)

CROSS JOIN (VALUES
    ('Arsenal', 'Home', 'Kit'),
    ('Arsenal', 'Away', 'Kit'), 
    ('Arsenal', 'Third', 'Kit'),
    ('Gunners', 'Classic', NULL),
    ('Emirates', 'Stadium', 'Edition'),
    ('Highbury', 'Legacy', NULL),
    ('Invincibles', 'Commemorative', NULL),
    ('North Bank', 'Supporter', NULL),
    ('Clock End', 'Fan', NULL),
    ('Canon', 'Vintage', NULL)
) AS product_names(name_prefix, type_name, name_suffix)

WHERE (seq.num + categories.id + brands.id) % 23 = 0
LIMIT 5000;

/* 6. Таблица: Значения характеристик для товаров */
INSERT INTO core.product_attributes (product_id, attribute_id, value)
SELECT 
    p.id as product_id,
    a.id as attribute_id,
    CASE 
        WHEN a.name = 'Размер' THEN 
            CASE 
                -- Для одежды (категории 1, 6)
                WHEN p.category_id IN (1, 6) THEN 
                    (ARRAY['XS','S','M','L','XL','XXL','XXXL'])[(RANDOM() * 6)::INT + 1]
                -- Для обуви (если бы была категория обуви)
                WHEN p.name LIKE '%бутс%' OR p.name LIKE '%обув%' THEN 
                    (35 + (RANDOM() * 12)::INT)::TEXT
                -- Для аксессуаров
                ELSE 'Универсальный'
            END
        
        WHEN a.name = 'Цвет' THEN 
            (ARRAY[
                'Красный', 'Белый', 'Черный', 'Синий', 'Золотой', 
                'Серебряный', 'Серый', 'Нavy', 'Оранжевый', 'Зеленый'
            ])[(RANDOM() * 9)::INT + 1]
        
        WHEN a.name = 'Объём (мл)' THEN 
            CASE 
                WHEN p.name LIKE '%кружк%' OR p.name LIKE '%чаш%' THEN 
                    (ARRAY['300','350','400','450','500'])[(RANDOM() * 4)::INT + 1]
                WHEN p.name LIKE '%бутыл%' THEN '1000'
                ELSE 'Не применимо'
            END
        
        WHEN a.name = 'Материал' THEN 
            CASE 
                WHEN p.category_id = 1 THEN  -- Одежда
                    (ARRAY['100% хлопок', 'Полиэстер', 'Хлопок 80%/Полиэстер 20%', 
                           'Флис', 'Трикотаж'])[(RANDOM() * 4)::INT + 1]
                WHEN p.category_id = 2 THEN  -- Ювелирные изделия
                    (ARRAY['Серебро 925', 'Сталь', 'Позолота', 'Мельхиор'])[(RANDOM() * 3)::INT + 1]
                WHEN p.category_id = 3 THEN  -- Аксессуары
                    (ARRAY['Полиэстер', 'Нейлон', 'Кожа', 'Искусственная кожа'])[(RANDOM() * 3)::INT + 1]
                WHEN p.category_id = 4 THEN  -- Дом и офис
                    (ARRAY['Керамика', 'Стекло', 'Металл', 'Дерево'])[(RANDOM() * 3)::INT + 1]
                WHEN p.category_id = 6 THEN  -- Спорт экипировка
                    (ARRAY['Синтетическая кожа', 'Полиуретан', 'Резина', 'ЭВА'])[(RANDOM() * 3)::INT + 1]
                ELSE 'Различные материалы'
            END
        
        WHEN a.name = 'Вес (г)' THEN 
            CASE 
                WHEN p.category_id = 1 THEN  -- Одежда
                    (150 + (RANDOM() * 350)::INT)::TEXT
                WHEN p.category_id = 2 THEN  -- Ювелирные изделия
                    (10 + (RANDOM() * 90)::INT)::TEXT
                WHEN p.category_id = 3 THEN  -- Аксессуары
                    (50 + (RANDOM() * 200)::INT)::TEXT
                WHEN p.category_id = 4 THEN  -- Дом и офис
                    (200 + (RANDOM() * 800)::INT)::TEXT
                WHEN p.category_id = 6 THEN  -- Спорт экипировка
                    (300 + (RANDOM() * 700)::INT)::TEXT
                ELSE (100 + (RANDOM() * 400)::INT)::TEXT
            END
    END as value

FROM core.products p
CROSS JOIN ref.attributes a
WHERE (p.id + a.id) % 3 != 0  
LIMIT 15000;

/* 7. Таблица: Заказы */
INSERT INTO core.orders (user_id, order_date, status)
SELECT 
    -- Случайный пользователь из существующих
    (SELECT id FROM core.users ORDER BY RANDOM() LIMIT 1) as user_id,
    
    -- Дата заказа (за последние 2 года)
    NOW() - (RANDOM() * 730)::INT * INTERVAL '1 day' as order_date,
    
    -- Статус заказа с реалистичным распределением
    CASE (RANDOM() * 100)::INT
        WHEN 0 THEN 'отменён'      -- 1% отмененных
        WHEN 1 THEN 'новый'        -- 1% новых
        WHEN 2 THEN 'оплачен'      -- 1% оплаченных
        ELSE 'доставлен'           -- 97% доставленных (большинство)
    END as status

FROM generate_series(1, 10000) as seq(num);

/* 8. Таблица: Состав заказа */
INSERT INTO core.order_items (order_id, product_id, quantity, price_at_purchase)
SELECT 
    o.id as order_id,
    p.id as product_id,
    -- Количество товаров (1-5 штук, чаще 1-2)
    GREATEST(1, (RANDOM() * 4)::INT) as quantity,
    -- Цена на момент покупки (может отличаться от текущей +-20%)
    p.price * (0.8 + RANDOM() * 0.4) as price_at_purchase

FROM core.orders o
CROSS JOIN LATERAL (
    -- Для каждого заказа берем 1-4 случайных товара
    SELECT id, price 
    FROM core.products 
    ORDER BY RANDOM() 
    LIMIT (1 + (RANDOM() * 3)::INT)
) p
LIMIT 30000;





/* 9. Таблица: Архивные заказы */
/* 10. Таблица: Состав архивных заказов */
SELECT core.archive_old_orders();



-- ==================================================
--                    indexes
-- ==================================================

-- Для пользователей
CREATE INDEX idx_users_email ON core.users(email);
CREATE INDEX idx_users_name ON core.users(full_name);

-- Для заказов  
CREATE INDEX idx_orders_user_id ON core.orders(user_id);
CREATE INDEX idx_orders_status ON core.orders(status);
CREATE INDEX idx_orders_date ON core.orders(order_date);

-- Для продуктов
CREATE INDEX idx_products_category ON core.products(category_id);
CREATE INDEX idx_products_price ON core.products(price);
CREATE INDEX idx_products_brand ON core.products(brand_id);

-- Для order_items
CREATE INDEX idx_order_items_order_id ON core.order_items(order_id);
CREATE INDEX idx_order_items_product_id ON core.order_items(product_id);

-- Для product_attributes
CREATE INDEX idx_product_attributes_product_id ON core.product_attributes(product_id);
CREATE INDEX idx_product_attributes_attribute_id ON core.product_attributes(attribute_id);



-- ==================================================
--                    views
-- ==================================================

-- Статистика пользователей
CREATE VIEW core.user_stats AS
SELECT 
    u.id,
    u.full_name,
    u.email,
    COUNT(o.id) as total_orders,
    SUM(oi.quantity * oi.price_at_purchase) as total_spent,
    MAX(o.order_date) as last_order_date
FROM core.users u
LEFT JOIN core.orders o ON u.id = o.user_id
LEFT JOIN core.order_items oi ON o.id = oi.order_id
GROUP BY u.id, u.full_name, u.email;

-- Статистика продуктов
CREATE VIEW core.product_stats AS
SELECT 
    p.id,
    p.name,
    p.price,
    c.name as category_name,
    COUNT(oi.product_id) as times_ordered,
    SUM(oi.quantity) as total_sold,
    AVG(oi.price_at_purchase) as avg_sale_price
FROM core.products p
JOIN ref.categories c ON p.category_id = c.id
LEFT JOIN core.order_items oi ON p.id = oi.product_id
GROUP BY p.id, p.name, p.price, c.name;

-- Для аналитики продаж
CREATE MATERIALIZED VIEW core.sales_analytics_mv AS
SELECT 
    DATE_TRUNC('month', o.order_date) as month,
    c.name as category,
    COUNT(DISTINCT o.id) as orders_count,
    COUNT(DISTINCT o.user_id) as unique_customers,
    SUM(oi.quantity) as items_sold,
    SUM(oi.quantity * oi.price_at_purchase) as revenue
FROM core.orders o
JOIN core.order_items oi ON o.id = oi.order_id
JOIN core.products p ON oi.product_id = p.id
JOIN ref.categories c ON p.category_id = c.id
WHERE o.status = 'доставлен'
GROUP BY DATE_TRUNC('month', o.order_date), c.name;

-- Функция обновления
CREATE OR REPLACE FUNCTION core.refresh_sales_analytics()
RETURNS void AS $$
BEGIN
    REFRESH MATERIALIZED VIEW core.sales_analytics_mv;
END;
$$ LANGUAGE plpgsql;



-- ==================================================
--                 recursions
-- ==================================================

