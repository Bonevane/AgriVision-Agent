"""
Wheat Rust Treatment Data Loader
Loads wheat rust treatment CSV data into ChromaDB vector store for RAG retrieval
"""

import pandas as pd
import os
from langchain_community.document_loaders import CSVLoader
from langchain_chroma import Chroma
from langchain_openai.embeddings import OpenAIEmbeddings
from langchain_text_splitters import RecursiveCharacterTextSplitter
from langchain_core.documents import Document
import warnings
warnings.filterwarnings('ignore')

def load_wheat_varieties_data():
    """
    Load wheat varieties CSV data into ChromaDB vector store
    """
    print("🌾 Loading Wheat Varieties Data into ChromaDB...")
    
    # Define paths for different wheat types
    csv_file_path = "Dataset/wheat_varieties.csv"
    
    # Check if CSV file exists
    if not os.path.exists(csv_file_path):
        print(f"❌ Error: CSV file not found at {csv_file_path}")
        return
    
    # Initialize embeddings
    try:
        try:
            from langchain_ollama import OllamaEmbeddings
            embeddings = OllamaEmbeddings(model="mxbai-embed-large:latest")
            print("📡 Using Ollama embeddings (mxbai-embed-large)")
        except ImportError:
            embeddings = OpenAIEmbeddings()
            print("📡 Using OpenAI embeddings")
    except Exception as e:
        print(f"❌ Error initializing embeddings: {e}")
        return
    
    try:
        # Load and separate by wheat type
        import pandas as pd
        df = pd.read_csv(csv_file_path)
        
        wheat_types = ["Winter Wheat", "Spring Wheat", "Durum Wheat"]
        wheat_type_mapping = {"Winter Wheat": "Winter", "Spring Wheat": "Spring", "Durum Wheat": "Durum"}
        
        for wheat_type in wheat_types:
            # Filter data for this wheat type
            type_data = df[df['wheat_type'] == wheat_type]
            
            if len(type_data) == 0:
                continue
                
            print(f"📄 Processing {wheat_type}: {len(type_data)} varieties")
            
            # Convert to documents
            documents = []
            for _, row in type_data.iterrows():
                content = "\n".join([f"{col}: {row[col]}" for col in df.columns])
                doc = Document(
                    page_content=content,
                    metadata={"source": csv_file_path, "wheat_type": wheat_type, "variety": row["variety_name"]}
                )
                documents.append(doc)
            
            # Split documents
            text_splitter = RecursiveCharacterTextSplitter(
                chunk_size=1500,
                chunk_overlap=150,
                separators=["\n\n", "\n", ", ", " "]
            )
            
            chunks = text_splitter.split_documents(documents)
            
            # Create vector store for this wheat type
            collection_name = wheat_type_mapping[wheat_type]
            db_path = f"database/chroma_db/chroma_wheat - {collection_name}"
            
            os.makedirs(os.path.dirname(db_path), exist_ok=True)
            
            print(f"🗄️  Creating ChromaDB vector store for {wheat_type} at: {db_path}")
            vectorstore = Chroma.from_documents(
                documents=chunks,
                embedding=embeddings,
                persist_directory=db_path,
                collection_name=collection_name
            )
            
            print(f"✅ Created {wheat_type} vector store with {len(chunks)} chunks")
        
        print("✅ Successfully created all wheat variety vector stores!")
        
    except Exception as e:
        print(f"❌ Error during wheat varieties data loading: {e}")
        import traceback
        traceback.print_exc()


def load_wheat_rust_treatment_data():
    """
    Load wheat rust treatment CSV data into ChromaDB vector store
    """
    print("🌾 Loading Wheat Rust Treatment Data into ChromaDB...")
    
    # Set your OpenAI API key (you can also use environment variable)
    # os.environ["OPENAI_API_KEY"] = "your_openai_api_key_here"
    
    # Define paths
    csv_file_path = "Dataset/wheat_rust_treatment.csv"
    db_path = "database/chroma_db/chroma_wheat - Rust_Treatment"
    
    # Check if CSV file exists
    if not os.path.exists(csv_file_path):
        print(f"❌ Error: CSV file not found at {csv_file_path}")
        return
    
    # Initialize embeddings
    try:
        # Try to use Ollama embeddings first (for local deployment)
        try:
            from langchain_ollama import OllamaEmbeddings
            embeddings = OllamaEmbeddings(model="mxbai-embed-large:latest")
            print("📡 Using Ollama embeddings (mxbai-embed-large)")
        except ImportError:
            # Fallback to OpenAI embeddings
            embeddings = OpenAIEmbeddings()
            print("📡 Using OpenAI embeddings")
    except Exception as e:
        print(f"❌ Error initializing embeddings: {e}")
        return
    
    try:
        # Load the CSV file using LangChain's CSVLoader
        print(f"📄 Loading CSV data from: {csv_file_path}")
        loader = CSVLoader(file_path=csv_file_path)
        documents = loader.load()
        
        print(f"📊 Loaded {len(documents)} documents from CSV")
        
        # Display sample document to verify structure
        if documents:
            print("📝 Sample document structure:")
            print(f"   Content preview: {documents[0].page_content[:200]}...")
            print(f"   Metadata: {documents[0].metadata}")
        
        # Split documents into chunks if needed (wheat rust treatments are usually short)
        text_splitter = RecursiveCharacterTextSplitter(
            chunk_size=1500,  # Larger chunks for treatment information
            chunk_overlap=150,
            separators=["\n\n", "\n", ", ", " "]
        )
        
        chunks = text_splitter.split_documents(documents)
        print(f"📄 Split into {len(chunks)} chunks")
        
        # Create ChromaDB directory if it doesn't exist
        os.makedirs(os.path.dirname(db_path), exist_ok=True)
        
        # Create vector store
        print(f"🗄️  Creating ChromaDB vector store at: {db_path}")
        vectorstore = Chroma.from_documents(
            documents=chunks,
            embedding=embeddings,
            persist_directory=db_path,
            collection_name="Rust_Treatment"
        )
        
        # Persist the vector store
        print("💾 Persisting vector store...")
        
        print(f"✅ Successfully created wheat rust treatment vector store!")
        print(f"   - Location: {db_path}")
        print(f"   - Collection: Rust_Treatment") 
        print(f"   - Documents: {len(documents)}")
        print(f"   - Chunks: {len(chunks)}")
        
        # Test retrieval
        print("\n🔍 Testing retrieval...")
        test_queries = [
            "propiconazole for leaf rust",
            "stripe rust fungicide",
            "stem rust treatment",
            "cultural control practices"
        ]
        
        retriever = vectorstore.as_retriever(search_kwargs={"k": 2})
        
        for query in test_queries:
            results = retriever.get_relevant_documents(query)
            print(f"   Query: '{query}' -> Found {len(results)} relevant documents")
            if results:
                # Show snippet of first result
                snippet = results[0].page_content[:100].replace('\n', ' ')
                print(f"     Sample: {snippet}...")
        
        return vectorstore
        
    except Exception as e:
        print(f"❌ Error during data loading: {e}")
        import traceback
        traceback.print_exc()
        return None

def verify_data_structure():
    """
    Verify the structure of the wheat rust treatment CSV data
    """
    print("🔍 Verifying Wheat Rust Treatment Data Structure...")
    
    csv_file_path = "Dataset/wheat_rust_treatment.csv"
    
    if not os.path.exists(csv_file_path):
        print(f"❌ CSV file not found: {csv_file_path}")
        return
    
    try:
        # Load CSV with pandas to analyze structure
        df = pd.read_csv(csv_file_path)
        
        print(f"📊 Dataset Overview:")
        print(f"   - Rows: {len(df)}")
        print(f"   - Columns: {len(df.columns)}")
        print(f"   - Column names: {list(df.columns)}")
        
        print(f"\n📋 Column Details:")
        for col in df.columns:
            unique_vals = df[col].nunique()
            sample_val = str(df[col].iloc[0])[:50]
            print(f"   - {col}: {unique_vals} unique values, sample: '{sample_val}...'")
        
        print(f"\n🌾 Rust Types Distribution:")
        print(df['rust_type'].value_counts())
        
        print(f"\n💊 Top Fungicides:")
        print(df['fungicide_active_ingredient'].value_counts().head())
        
        print(f"\n📈 Efficacy Ratings:")
        efficacy_stats = df['efficacy_rating'].str.rstrip('%').astype(float)
        print(f"   - Mean: {efficacy_stats.mean():.1f}%")
        print(f"   - Range: {efficacy_stats.min():.0f}% - {efficacy_stats.max():.0f}%")
        
    except Exception as e:
        print(f"❌ Error analyzing data: {e}")

if __name__ == "__main__":
    print("🌾 Wheat Rust Treatment Data Loader")
    print("=" * 50)
    
    # First verify the data structure
    verify_data_structure()
    
    print("\n" + "=" * 50)
    
    # Load wheat varieties data
    load_wheat_varieties_data()
    
    print("\n" + "=" * 50)
    
    # Then load the rust treatment data into ChromaDB
    vectorstore = load_wheat_rust_treatment_data()
    
    if vectorstore:
        print("\n✅ All data loading completed successfully!")
        print("🎯 You can now use the wheat_info_tool and rust_treatment_tool for RAG-based queries")
    else:
        print("\n❌ Data loading failed!")
