CREATE TABLE fichas_productor (
    organizacion_id uuid NOT NULL REFERENCES organizaciones(id),
    id uuid NOT NULL,
    nombre text NOT NULL CHECK (length(btrim(nombre)) BETWEEN 1 AND 120),
    comunidad text NOT NULL CHECK (length(btrim(comunidad)) BETWEEN 1 AND 120),
    actualizado_ms bigint NOT NULL CHECK (actualizado_ms > 0),
    eliminado boolean NOT NULL,
    cursor bigint GENERATED ALWAYS AS IDENTITY,
    PRIMARY KEY (organizacion_id, id)
);
CREATE UNIQUE INDEX fichas_productor_cursor ON fichas_productor (organizacion_id, cursor);
